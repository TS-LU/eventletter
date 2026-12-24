defmodule Keila.Mcp.Client do
  @moduledoc """
  The program that asks for access (ADR 0042).

  A client is named by an `https` address, at which it publishes its name and
  the addresses it may be sent back to (OAuth Client ID Metadata Document).
  Only hosts in `MCP_CLIENT_HOSTS` are accepted.
  """
  alias Keila.{Mcp, SafeFetch}

  @enforce_keys [:id, :name, :redirect_uris]
  defstruct [:id, :name, :redirect_uris]

  @type t :: %__MODULE__{id: String.t(), name: String.t(), redirect_uris: [String.t()]}

  @max_bytes 20_000
  @max_name 80
  @loopback ["localhost", "127.0.0.1", "::1"]

  @doc "Reads the document of a client. Nothing is fetched from a host that is not accepted."
  @spec fetch(term()) :: {:ok, t()} | {:error, :not_allowed | :unavailable}
  def fetch(id) do
    if allowed?(id) do
      with {:ok, document} <- load(id),
           {:ok, client} <- parse(id, document) do
        {:ok, client}
      else
        _ -> {:error, :unavailable}
      end
    else
      {:error, :not_allowed}
    end
  end

  defp allowed?(id) when is_binary(id) do
    with {:ok, %URI{scheme: "https", userinfo: nil, fragment: nil, port: 443} = uri} <-
           URI.new(id),
         true <- is_binary(uri.host) and uri.path not in [nil, "/"],
         true <- Enum.all?(String.split(uri.path, "/"), &(&1 not in [".", ".."])) do
      hosts = Mcp.client_hosts()
      "*" in hosts or String.downcase(uri.host) in hosts
    else
      _ -> false
    end
  end

  defp allowed?(_id), do: false

  # Tests replace the loader, because a client is never on a private address.
  defp load(id) do
    loader = :keila |> Application.get_env(__MODULE__, []) |> Keyword.get(:loader, &download/1)
    loader.(id)
  end

  defp download(id) do
    collect = fn data, acc -> {:cont, [acc | data]} end
    collector = {[], collect, &Jason.decode(IO.iodata_to_binary(&1))}

    SafeFetch.get(id, collector,
      timeout: 5_000,
      finish_timeout: 1_000,
      max_bytes: @max_bytes,
      max_redirects: 0,
      accept: "application/json"
    )
  end

  defp parse(id, %{"client_id" => id, "client_name" => name, "redirect_uris" => uris})
       when is_binary(name) and is_list(uris) do
    name = name |> String.replace(~r/[\p{C}\s]+/u, " ") |> String.trim()
    uris = Enum.filter(uris, &safe_redirect?/1)

    if name != "" and uris != [],
      do: {:ok, %__MODULE__{id: id, name: String.slice(name, 0, @max_name), redirect_uris: uris}},
      else: :error
  end

  defp parse(_id, _document), do: :error

  defp safe_redirect?(uri) when is_binary(uri) do
    case URI.new(uri) do
      {:ok, %URI{userinfo: nil, fragment: nil, host: host, scheme: scheme}}
      when is_binary(host) and host != "" ->
        scheme == "https" or (scheme == "http" and host in @loopback)

      _ ->
        false
    end
  end

  defp safe_redirect?(_uri), do: false

  @doc """
  Whether the client may be sent back to `uri`. It has to be one of its
  addresses, letter for letter. Only the port of a program on the person's own
  computer may differ, because it changes with every start (RFC 8252).
  """
  @spec redirect_allowed?(t(), term()) :: boolean()
  def redirect_allowed?(%__MODULE__{redirect_uris: uris}, uri) do
    safe_redirect?(uri) and
      (uri in uris or
         (local?(uri) and Enum.any?(uris, &(local?(&1) and without_port(&1) == without_port(uri)))))
  end

  @doc "Whether the address belongs to a program on the person's own computer."
  @spec local?(String.t()) :: boolean()
  def local?(uri) do
    uri = URI.parse(uri)
    uri.scheme == "http" and uri.host in @loopback
  end

  defp without_port(uri) do
    uri = URI.parse(uri)
    {uri.host, uri.path || "/", uri.query}
  end
end
