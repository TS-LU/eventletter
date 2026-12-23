defmodule Keila.Mailings.BlockText do
  @moduledoc """
  What the blocks inserted into a newsletter have in common (events and polls):
  how an address is written into the text, and whether a block is still there.
  """

  alias Keila.Mailings.Campaign

  # The same address without characters that mean something in Liquid,
  # Markdown or an attribute
  @url_escapes %{
    "{" => "%7B",
    "}" => "%7D",
    "(" => "%28",
    ")" => "%29",
    "<" => "%3C",
    ">" => "%3E",
    "\"" => "%22",
    "'" => "%27",
    "\\" => "%5C",
    " " => "%20"
  }

  @doc "An address as it is written into the newsletter."
  @spec clean_url(String.t()) :: String.t()
  def clean_url(url),
    do: String.replace(url, Map.keys(@url_escapes), &Map.fetch!(@url_escapes, &1))

  @text_fields [:text_body, :html_body, :mjml_body]
  @map_fields [:json_body, :text_content, :html_content, :mjml_content]

  @doc "Whether the title or the address of a block is still in the text of the campaign."
  @spec mentioned?(Campaign.t(), String.t(), String.t() | nil) :: boolean()
  def mentioned?(%Campaign{} = campaign, title, url) do
    content =
      (@text_fields ++ @map_fields)
      |> Enum.flat_map(&strings(Map.get(campaign, &1)))
      |> Enum.map(&plain/1)

    title = words(title)
    url = url && clean_url(url)

    Enum.any?(content, fn text ->
      (title != "  " and String.contains?(words(text), title)) or
        (is_binary(url) and String.contains?(text, url))
    end)
  end

  defp strings(value) when is_binary(value), do: [value]
  defp strings(value) when is_map(value), do: value |> Map.values() |> strings()
  defp strings(value) when is_list(value), do: Enum.flat_map(value, &strings/1)
  defp strings(_value), do: []

  @entities %{
    "&lt;" => "<",
    "&gt;" => ">",
    "&quot;" => "\"",
    "&#39;" => "'",
    "&nbsp;" => " ",
    "&amp;" => "&"
  }

  # Text without what Markdown and HTML add to it. Addresses of links stay.
  defp plain(text) do
    text
    |> String.replace("\u2060", "")
    |> String.replace(Map.keys(@entities), &Map.fetch!(@entities, &1))
    |> String.replace(~r/\\([[:punct:]])/, "\\1")
  end

  # Words only, so that other quotation marks or a line break do not matter.
  defp words(text),
    do:
      " " <>
        (text |> String.downcase() |> String.replace(~r/[^\p{L}\p{N}]+/u, " ") |> String.trim()) <>
        " "
end
