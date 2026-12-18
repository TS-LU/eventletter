defmodule KeilaWeb.Gettext.MarkdownHelpers do
  @moduledoc """
  Module with convenience macros for translating and rendering markdown content.
  """

  @doc """
  Makes a value safe to put into a Markdown text: HTML and Markdown characters
  are escaped so that it shows as it is typed.
  """
  @spec escape_markdown(String.t()) :: String.t()
  def escape_markdown(value) do
    value
    |> to_string()
    |> String.replace(~r/[\\`*_{}\[\]()#+\-.!|~:@]/, "\\\\\\0")
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end

  @doc """
  Convenience macro for translating Markdown strings. Returns `{:safe, html}`.
  """
  defmacro gettext_md(msgid, bindings \\ Macro.escape(%{})) do
    quote do
      gettext(unquote(msgid), unquote(bindings))
      |> Keila.Markdown.to_html!()
      |> then(fn html -> {:safe, html} end)
    end
  end

  @doc """
  Convenience macro for translating Markdown strings while specifying a domain.
  Links to other sites open in a new tab.

  Returns `{:safe, html}`.
  """
  defmacro dgettext_md(domain, msgid, bindings \\ Macro.escape(%{})) do
    quote do
      dgettext(unquote(domain), unquote(msgid), unquote(bindings))
      |> Keila.Markdown.to_html!()
      |> KeilaWeb.Gettext.MarkdownHelpers.add_target()
      |> then(fn html -> {:safe, html} end)
    end
  end

  @doc "Adds `target=\"_blank\"` to the links that lead to another site."
  def add_target(html) do
    String.replace(html, ~r{<a href="(?=https?://)}, ~s(<a target="_blank" href="))
  end
end
