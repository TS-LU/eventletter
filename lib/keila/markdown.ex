defmodule Keila.Markdown do
  @moduledoc """
  Turns Markdown into HTML, for emails, signatures and the texts of the
  interface.

  It keeps what authors of emails are used to: raw HTML stays as written, web
  addresses become links, and quotes and dashes are set typographically. Values
  of attributes are escaped (ADR 0027).
  """

  @options [
    extension: [table: true, strikethrough: true, autolink: true],
    parse: [smart: true],
    # Email authors write HTML between their Markdown, so it is kept.
    render: [unsafe: true],
    syntax_highlight: nil
  ]

  @doc "Returns the HTML of `markdown`."
  @spec to_html(String.t()) :: {:ok, String.t()} | {:error, term()}
  def to_html(markdown) when is_binary(markdown) do
    with {:ok, html} <- MDEx.to_html(markdown, @options) do
      # Without this, browsers center the head cells of a table.
      {:ok, String.replace(html, "<th>", ~s(<th style="text-align: left;">))}
    end
  end

  @doc "Like `to_html/1`, and raises when the text cannot be rendered."
  @spec to_html!(String.t()) :: String.t()
  def to_html!(markdown) do
    {:ok, html} = to_html(markdown)
    html
  end
end
