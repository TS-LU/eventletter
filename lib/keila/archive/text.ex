defmodule Keila.Archive.Text do
  @moduledoc """
  The text of an HTML email as paragraphs for the archive (ADR 0026). Links
  keep their address, images their description. Nothing is loaded from the
  network.
  """

  @blocks ~w(address article aside blockquote div dl dt dd figure footer h1 h2
             h3 h4 h5 h6 header hr main nav ol p pre section table tbody thead
             tfoot tr ul)

  @invisible ~r/[\x{00AD}\x{034F}\x{200B}-\x{200F}\x{2060}\x{FEFF}]/u

  @doc "Splits an HTML document into paragraphs of plain text."
  @spec from_html(String.t()) :: [String.t()]
  def from_html(html) when is_binary(html) do
    case Floki.parse_document(html) do
      {:ok, tree} -> tree |> walk() |> IO.iodata_to_binary() |> paragraphs()
      _ -> []
    end
  end

  @doc "Splits plain text into paragraphs."
  @spec paragraphs(String.t() | nil) :: [String.t()]
  def paragraphs(text) do
    text
    |> to_string()
    |> String.replace("\r\n", "\n")
    |> String.replace(@invisible, "")
    |> String.split(~r/\n[^\S\n]*\n/u)
    |> Enum.map(&tidy/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp tidy(paragraph) do
    paragraph
    |> String.split("\n")
    |> Enum.map(&(&1 |> String.replace(~r/[\s\x{00A0}]+/u, " ") |> String.trim()))
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
  end

  defp walk(nodes) when is_list(nodes), do: Enum.map(nodes, &walk/1)
  defp walk(text) when is_binary(text), do: String.replace(text, ~r/\s+/u, " ")
  defp walk({tag, _, _}) when tag in ~w(head script style title), do: []
  defp walk({"br", _, _}), do: "\n"

  defp walk({tag, attrs, children}) do
    cond do
      hidden?(attrs) -> []
      tag == "a" -> link(attrs, children)
      tag == "img" -> image(attrs)
      tag == "li" -> ["\n• ", walk(children), "\n"]
      tag in ["td", "th"] -> [walk(children), " "]
      tag in @blocks -> ["\n\n", walk(children), "\n\n"]
      true -> walk(children)
    end
  end

  defp walk(_comment_or_doctype), do: []

  defp hidden?(attrs) do
    style = attribute(attrs, "style") |> String.downcase() |> String.replace(" ", "")
    String.contains?(style, "display:none")
  end

  defp link(attrs, children) do
    text = walk(children)
    href = attribute(attrs, "href")
    plain = text |> IO.iodata_to_binary() |> String.trim()

    if String.starts_with?(href, ["http://", "https://", "mailto:"]) and
         href not in [plain, "mailto:" <> plain] do
      [text, " (", href, ")"]
    else
      text
    end
  end

  defp image(attrs) do
    case String.trim(attribute(attrs, "alt")) do
      "" -> []
      alt -> [" [", alt, "] "]
    end
  end

  defp attribute(attrs, name),
    do: Enum.find_value(attrs, "", fn {key, value} -> if key == name, do: value end)
end
