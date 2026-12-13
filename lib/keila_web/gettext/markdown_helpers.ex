defmodule KeilaWeb.Gettext.MarkdownHelpers do
  @moduledoc """
  Module with convenience macros for translating and rendering markdown content.
  """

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
