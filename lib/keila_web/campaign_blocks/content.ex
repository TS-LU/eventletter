defmodule KeilaWeb.CampaignBlocks.Content do
  @moduledoc """
  A block of a newsletter, such as an event or a poll, for each kind of editor.

  It is finished content that can be edited afterwards, without Liquid. Texts
  of other people are passed through `clean/1` first; they are escaped here for
  the format.
  """

  @word_joiner "\u2060"
  @languages ~w(de fr lb en)

  @type facts :: %{
          title: String.t(),
          strong: String.t() | nil,
          details: [String.t()],
          zone: String.t() | nil,
          text: String.t() | nil,
          button: {String.t(), String.t()} | nil
        }

  @doc "Languages a block can be written in."
  def languages, do: @languages

  @doc """
  One line, without anything a renderer would replace: what looks like Liquid
  or like a placeholder such as `%Name%` is broken up with an invisible word
  joiner. An encoded character of an address, such as %C3, stays whole.
  """
  @spec clean(String.t() | nil) :: String.t() | nil
  def clean(nil), do: nil

  def clean(text) do
    case text |> String.replace(~r/\s+/u, " ") |> String.trim() do
      "" ->
        nil

      text ->
        text
        |> String.replace(~r/\{(?=[{%])/, "{" <> @word_joiner)
        |> String.replace(~r/%(?=\p{L})(?![0-9A-F]{2})/u, "%" <> @word_joiner)
    end
  end

  @doc """
  Writes the block for a campaign of `type`: the title, the line that matters
  most (`strong`), the `details` line by line, the note on the time zone, an
  own paragraph of `text` and the `button`. What is `nil` or empty is left out.

  Returns the `type` with the `content`: a list of blocks for the block
  editor, else text. MJML comes twice, as a `section` and as `parts` for a
  place that is already inside a column.
  """
  @spec render(facts(), atom(), Keila.Projects.Project.id()) :: map()
  def render(facts, :block, _project_id) do
    details = Enum.map_join(facts.details, "<br>", &html/1)

    content =
      [
        %{type: "header", data: %{text: html(facts.title), level: 2}},
        paragraph(join([facts.strong && "<b>#{html(facts.strong)}</b>", details], "<br>")),
        facts.zone && paragraph("<i>#{html(facts.zone)}</i>"),
        facts.text && paragraph(html(facts.text)),
        with {label, url} <- facts.button do
          %{type: "button", data: %{label: html(label), url: url, centered: false}}
        end
      ]
      |> Enum.reject(&(&1 in [nil, false]))

    %{type: :block, content: content}
  end

  def render(facts, :markdown, _project_id) do
    lines =
      [facts.strong && "**#{markdown(facts.strong)}**" | Enum.map(facts.details, &markdown/1)]

    content =
      [
        "### " <> markdown(facts.title),
        join(lines, "  \n"),
        facts.zone && "*#{markdown(facts.zone)}*",
        facts.text && markdown(facts.text),
        with({label, url} <- facts.button, do: "#### [#{markdown(label)}](#{url})")
      ]
      |> join("\n\n")

    %{type: :markdown, content: content}
  end

  def render(facts, :text, _project_id) do
    content =
      [
        join([facts.title, facts.strong | facts.details] ++ [facts.zone], "\n"),
        facts.text,
        with({label, url} <- facts.button, do: "#{label}: #{url}")
      ]
      |> join("\n\n")

    %{type: :text, content: content}
  end

  def render(facts, :mjml, project_id) do
    club = KeilaWeb.VisualEditor.club(project_id)
    body = ~s(font-family="#{club.body_font}")
    dark = ~s(color="#{html(club.accent_dark)}" font-weight="bold")
    details = Enum.map_join(facts.details, "<br/>", &html/1)

    parts =
      [
        ~s(<mj-text font-family="#{club.heading_font}" #{dark} font-size="20px">#{html(facts.title)}</mj-text>),
        facts.strong && ~s(<mj-text #{body} #{dark}>#{html(facts.strong)}</mj-text>),
        details != "" && ~s(<mj-text #{body}>#{details}</mj-text>),
        facts.zone &&
          ~s(<mj-text #{body} color="#4b5563" font-size="13px">#{html(facts.zone)}</mj-text>),
        facts.text && ~s(<mj-text #{body}>#{html(facts.text)}</mj-text>),
        with {label, url} <- facts.button do
          ~s(<mj-button href="#{html(url)}" background-color="#{html(club.accent)}" color="#{html(club.accent_text)}" #{body}>#{html(label)}</mj-button>)
        end
      ]
      |> join("\n")

    section =
      ~s(<mj-section background-color="#f4f4f5" padding="16px">\n<mj-column>\n) <>
        parts <> "\n</mj-column>\n</mj-section>"

    %{type: :mjml, content: section, parts: parts}
  end

  def render(facts, :html, project_id) do
    club = KeilaWeb.VisualEditor.club(project_id)
    dark = "color: #{club.accent_dark}; font-weight: bold;"
    details = Enum.map_join(facts.details, "<br>", &html/1)

    lines =
      [
        ~s(<p style="margin: 0 0 8px; font-family: #{club.heading_font}; font-size: 20px; #{dark}">#{html(facts.title)}</p>),
        facts.strong && ~s(<p style="margin: 0 0 8px; #{dark}">#{html(facts.strong)}</p>),
        details != "" && ~s(<p style="margin: 0 0 8px;">#{details}</p>),
        facts.zone &&
          ~s(<p style="margin: 0 0 8px; font-size: 13px; color: #4b5563;">#{html(facts.zone)}</p>),
        facts.text && ~s(<p style="margin: 0 0 8px;">#{html(facts.text)}</p>),
        with {label, url} <- facts.button do
          style =
            "display: inline-block; padding: 10px 20px; border-radius: 4px; " <>
              "background: #{club.accent}; color: #{club.accent_text}; text-decoration: none;"

          ~s(<p style="margin: 16px 0 0;"><a href="#{html(url)}" style="#{html(style)}">#{html(label)}</a></p>)
        end
      ]
      |> join("\n")

    content =
      ~s(<div style="margin: 16px 0; padding: 16px; background: #f4f4f5; color: #111827; font-family: #{club.body_font};">\n) <>
        lines <> "\n</div>"

    %{type: :html, content: content}
  end

  defp paragraph(""), do: nil
  defp paragraph(text), do: %{type: "paragraph", data: %{text: text}}

  defp join(parts, separator),
    do: parts |> Enum.reject(&(&1 in [nil, false, ""])) |> Enum.join(separator)

  defp html(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  @address ~r/(?:https?:\/\/|www\.)(?:\([^\s<>()]*\)|[^\s<>()])+(?<![.,;:!?"'\]])|[\w.+-]+@[\w-]+(?:\.[\w-]+)+/u

  # The renderer makes links of addresses. Escaped characters would become part
  # of the link, so addresses are written as links instead.
  defp markdown(text) do
    @address
    |> Regex.split(text, include_captures: true)
    |> Enum.with_index()
    |> Enum.map_join(fn
      {text, 0} -> text |> escape_markdown() |> escape_line_start()
      {text, i} when rem(i, 2) == 0 -> escape_markdown(text)
      {"www." <> _ = address, _i} -> "[#{escape_markdown(address)}](<http://#{address}>)"
      {address, _i} -> "<#{address}>"
    end)
  end

  defp escape_markdown(text),
    do: String.replace(text, ~r/[\\`*_\[\]<>#~|]|&(?=[\w#]+;)|!(?=\[)/, "\\\\\\0")

  # These characters start a list or a line under a heading only at the start
  # of a line.
  defp escape_line_start(text) do
    text
    |> String.replace(~r/^[-+=]/, "\\\\\\0")
    |> String.replace(~r/^(\d{1,9})([.)])/, "\\1\\\\\\2")
  end
end
