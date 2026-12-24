defmodule Keila.Bounces.Report do
  @moduledoc """
  Reads a delivery status report (RFC 3464): which recipients failed, and the
  message id header of the returned email.
  """

  @type t :: %{message_id: String.t(), failures: [{String.t(), :hard | :soft}]}

  @doc "Whether a `Content-Type` header announces a delivery status report."
  @spec report_type?(String.t()) :: boolean()
  def report_type?(header) do
    header = header |> String.downcase() |> String.replace(~r/\s+/, " ")

    String.contains?(header, "multipart/report") and
      String.match?(header, ~r/report-type ?= ?"?delivery-status/)
  end

  @doc "Parses an email. Everything that is not a usable report is ignored."
  @spec parse(binary()) :: {:ok, t()} | :ignore
  def parse(raw) when is_binary(raw) and raw != "" do
    {"multipart", "report", _headers, _params, parts} = decode(raw)

    failures =
      for {type, subtype, _, _, body} <- parts,
          {type, subtype} in [
            {"message", "delivery-status"},
            {"message", "global-delivery-status"}
          ],
          failure <- failures(body),
          do: failure

    message_id = Enum.find_value(parts, &original_message_id/1)

    if failures != [] and message_id,
      do: {:ok, %{message_id: message_id, failures: failures}},
      else: :ignore
  rescue
    _ -> :ignore
  catch
    _, _ -> :ignore
  end

  def parse(_), do: :ignore

  # No charset conversion: only ASCII header values are read.
  defp decode(raw), do: raw |> :mimemail.decode(encoding: :none) |> normalize()

  defp normalize({type, subtype, headers, params, body}) do
    body =
      cond do
        is_list(body) -> Enum.map(body, &normalize/1)
        is_tuple(body) -> normalize(body)
        true -> body
      end

    {String.downcase(type), String.downcase(subtype), headers, params, body}
  end

  defp original_message_id({"message", subtype, _, _, {_, _, headers, _, _}})
       when subtype in ["rfc822", "global"],
       do: message_id(headers)

  defp original_message_id({type, subtype, _, _, body})
       when {type, subtype} in [
              {"text", "rfc822-headers"},
              {"message", "rfc822-headers"},
              {"message", "global-headers"},
              {"message", "rfc822"}
            ] and is_binary(body),
       do: body |> header_block() |> message_id()

  defp original_message_id(_), do: nil

  defp message_id(headers) do
    name = String.downcase(Keila.Delivery.header())

    Enum.find_value(headers, fn {key, value} ->
      if String.downcase(key) == name, do: String.trim(value)
    end)
  end

  defp header_block(text) do
    text
    |> String.trim_leading()
    |> String.split(~r/\r?\n\r?\n/, parts: 2)
    |> hd()
    |> String.replace(~r/\r?\n[ \t]+/, " ")
    |> String.split(~r/\r?\n/)
    |> Enum.flat_map(fn line ->
      case String.split(line, ":", parts: 2) do
        [key, value] -> [{key, String.trim(value)}]
        _ -> []
      end
    end)
  end

  # One block of fields per recipient, after a block about the message.
  defp failures(body) when is_binary(body) do
    body
    |> String.split(~r/\r?\n[ \t]*\r?\n/, trim: true)
    |> Enum.flat_map(fn block ->
      fields = block |> header_block() |> Map.new(fn {k, v} -> {String.downcase(k), v} end)

      with "failed" <- fields |> Map.get("action", "") |> String.downcase(),
           kind when kind != nil <- kind(Map.get(fields, "status", "")) do
        for name <- ["final-recipient", "original-recipient"],
            address = address(fields[name]),
            do: {address, kind}
      else
        _ -> []
      end
    end)
  end

  defp failures(_), do: []

  defp kind("5." <> _), do: :hard
  defp kind("4." <> _), do: :soft
  defp kind(_), do: nil

  # "rfc822; person@example.org"
  defp address(nil), do: nil

  defp address(value) do
    case String.split(value, ";", parts: 2) do
      [_type, address] ->
        address |> String.trim() |> String.trim_leading("<") |> String.trim_trailing(">")

      _ ->
        nil
    end
  end
end
