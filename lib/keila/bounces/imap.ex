defmodule Keila.Bounces.IMAP do
  @moduledoc """
  The few IMAP commands needed to read a mailbox (RFC 3501), over TLS with a
  checked certificate. Errors never contain what was sent, so that the password
  stays out of logs.
  """

  @timeout 30_000
  # A search over a large mailbox answers with one long line.
  @max_line 5_000_000
  @max_literal 11_000_000

  @doc """
  Connects and signs in. `transport: :tcp` is meant for tests only and is not
  reachable through a setting.
  """
  def connect(config) do
    host = String.to_charlist(config[:host])
    base = [:binary, active: false, packet: :line, send_timeout: @timeout]

    {transport, options, port} =
      case config[:transport] do
        :tcp -> {:gen_tcp, base, config[:port]}
        _ -> {:ssl, base ++ :tls_certificate_check.options(config[:host]), config[:port] || 993}
      end

    with {:ok, socket} <- transport.connect(host, port, options, @timeout) do
      conn = {transport, socket}

      with {:ok, _greeting} <- read_response(conn),
           {:ok, _} <-
             command(conn, ["LOGIN ", quote_(config[:user]), " ", quote_(config[:password])]) do
        {:ok, conn}
      else
        error ->
          transport.close(socket)

          case error do
            {:error, :refused} -> {:error, :login_failed}
            other -> other
          end
      end
    end
  end

  def close({transport, socket} = conn) do
    command(conn, "LOGOUT")
    transport.close(socket)
  end

  @doc "Opens a folder read-only and returns its UIDVALIDITY."
  def examine(conn, folder) do
    with {:ok, responses} <- command(conn, ["EXAMINE ", quote_(folder)]) do
      case find(responses, ~r/\[UIDVALIDITY (\d+)\]/) do
        [_, value] -> {:ok, String.to_integer(value)}
        nil -> {:error, :no_uidvalidity}
      end
    end
  end

  @doc "UIDs of the emails after `last`, oldest first."
  def uids_after(conn, last) do
    with {:ok, responses} <- command(conn, "UID SEARCH UID #{last + 1}:*") do
      uids =
        for {"* SEARCH" <> rest, _} <- responses,
            number <- String.split(rest),
            uid = String.to_integer(number),
            # "n:*" also returns the last email if its UID is below n
            uid > last,
            do: uid

      {:ok, Enum.sort(uids)}
    end
  end

  @doc "Size and `Content-Type` header of an email, without marking it as read."
  def fetch_content_type(conn, uid) do
    query = "UID FETCH #{uid} (RFC822.SIZE BODY.PEEK[HEADER.FIELDS (CONTENT-TYPE)])"

    with {:ok, responses} <- command(conn, query) do
      size =
        case find(responses, ~r/RFC822\.SIZE (\d+)/) do
          [_, value] -> String.to_integer(value)
          nil -> 0
        end

      {:ok, size, literal(responses)}
    end
  end

  @doc "The whole email, without marking it as read."
  def fetch(conn, uid) do
    with {:ok, responses} <- command(conn, "UID FETCH #{uid} (BODY.PEEK[])") do
      {:ok, literal(responses)}
    end
  end

  defp literal(responses),
    do: Enum.find_value(responses, "", fn {_, literals} -> List.first(literals) end)

  defp find(responses, regex),
    do: Enum.find_value(responses, fn {line, _} -> Regex.run(regex, line) end)

  defp quote_(value) do
    value = to_string(value)

    if String.contains?(value, ["\r", "\n", <<0>>]),
      do: raise(ArgumentError, "line break in a bounce mailbox setting")

    [?", value |> String.replace("\\", "\\\\") |> String.replace("\"", "\\\""), ?"]
  end

  defp command({transport, socket} = conn, command) do
    with :ok <- transport.send(socket, ["a1 ", command, "\r\n"]) do
      collect(conn, [])
    end
  end

  defp collect(conn, responses) do
    case read_response(conn) do
      {:ok, {"a1 OK" <> _, _}} -> {:ok, Enum.reverse(responses)}
      {:ok, {"a1 " <> _, _}} -> {:error, :refused}
      {:ok, response} -> collect(conn, [response | responses])
      error -> error
    end
  end

  # One response: its text and the literals ("{n}" followed by n bytes) in it.
  defp read_response(conn, text \\ "", literals \\ []) do
    with {:ok, line} <- read_line(conn, "") do
      text = text <> line

      case Regex.run(~r/\{(\d+)\}$/, line) do
        [_, length] ->
          with {:ok, data} <- read_literal(conn, String.to_integer(length)) do
            read_response(conn, text, literals ++ [data])
          end

        nil ->
          {:ok, {text, literals}}
      end
    end
  end

  # In line mode a long line arrives in several parts.
  defp read_line(_conn, line) when byte_size(line) > @max_line, do: {:error, :too_large}

  defp read_line({transport, socket} = conn, line) do
    with {:ok, part} <- transport.recv(socket, 0, @timeout) do
      line = line <> part

      if String.ends_with?(line, "\r\n"),
        do: {:ok, binary_part(line, 0, byte_size(line) - 2)},
        else: read_line(conn, line)
    end
  end

  defp read_literal(_conn, 0), do: {:ok, ""}
  defp read_literal(_conn, length) when length > @max_literal, do: {:error, :too_large}

  defp read_literal({transport, socket} = conn, length) do
    with :ok <- setopts(conn, packet: :raw),
         {:ok, data} <- transport.recv(socket, length, @timeout),
         :ok <- setopts(conn, packet: :line) do
      {:ok, data}
    end
  end

  defp setopts({:ssl, socket}, options), do: :ssl.setopts(socket, options)
  defp setopts({:gen_tcp, socket}, options), do: :inet.setopts(socket, options)
end
