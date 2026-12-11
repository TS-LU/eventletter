defmodule KeilaWeb.ThemeHelpers do
  @moduledoc """
  Helpers for applying the theme (ADR 0004) in layouts.

  The theme is resolved from the project of the page: the current project
  in the interface, the project of a public form or event, or the
  `project_id` in the path (unsubscribe links). Other pages use the
  instance theme.
  """
  use Phoenix.Component

  alias Keila.Themes
  alias Keila.Themes.Theme

  @doc "Returns the theme for the given template assigns."
  @spec theme(map()) :: Theme.t()
  def theme(%{theme: %Theme{} = theme}), do: theme
  def theme(assigns), do: assigns |> project_id() |> safe_get_theme()

  defp project_id(assigns) do
    cond do
      match?(%{id: _}, assigns[:current_project]) -> assigns.current_project.id
      match?(%{project_id: id} when is_binary(id), assigns[:form]) -> assigns.form.project_id
      match?(%{project_id: id} when is_binary(id), assigns[:event]) -> assigns.event.project_id
      match?(%Plug.Conn{}, assigns[:conn]) -> assigns.conn.path_params["project_id"]
      true -> nil
    end
  end

  defp safe_get_theme(project_id) do
    Themes.get_theme(project_id)
  rescue
    Ecto.Query.CastError -> Themes.get_theme(nil)
  end

  @doc "Inline style with the theme's CSS custom properties for the root element."
  @spec theme_style(Theme.t()) :: String.t()
  def theme_style(%Theme{} = theme), do: Themes.css_variables(theme)

  @doc """
  `<style>` element with `@font-face` rules for instance fonts. The rules
  only contain fixed font names and URLs of this application.
  """
  attr :theme, Theme, required: true

  def theme_font_faces(assigns) do
    assigns = assign(assigns, :css, Themes.font_face_css(assigns.theme))

    ~H"""
    <style :if={@css}>
      <%= Phoenix.HTML.raw(@css) %>
    </style>
    """
  end

  @doc "Favicon link for a theme with a logo."
  attr :theme, Theme, required: true

  def theme_favicon(assigns) do
    ~H"""
    <link :if={@theme.logo_url} rel="icon" href={@theme.logo_url} />
    """
  end

  @doc """
  The theme's logo as an image, or the default EventLetter mark. SVG logos
  are only ever shown through `img`, so scripts in them do not run.

  `class` sizes the default mark. `img_class` sizes an uploaded logo; give it
  a fixed height and `w-auto` with a `max-w-*` so wide logos keep their
  proportions. Without it, `class` is used for both.
  """
  attr :theme, Theme, required: true
  attr :class, :string, default: "h-10 w-10"
  attr :img_class, :string, default: nil

  def theme_logo(assigns) do
    ~H"""
    <%= if @theme.logo_url do %>
      <img
        src={@theme.logo_url}
        alt={@theme.name}
        class={["object-contain object-left", @img_class || @class]}
      />
    <% else %>
      <span class={["flex", @class]}>{KeilaWeb.IconHelper.render_icon(:logo)}</span>
    <% end %>
    """
  end

  @doc """
  "based on Keila" under the name, only for the default EventLetter brand.
  """
  attr :theme, Theme, required: true
  attr :class, :string, default: "block text-xs font-normal opacity-70"

  def based_on_keila(assigns) do
    ~H"""
    <span :if={Themes.default_brand?(@theme)} class={@class}>based on Keila</span>
    """
  end

  @doc """
  Small brand line at the end of public pages, only for the default brand:
  the EventLetter mark, the name and "based on Keila".
  """
  attr :theme, Theme, required: true

  def public_brand_footer(assigns) do
    ~H"""
    <footer
      :if={Themes.default_brand?(@theme)}
      class="mt-8 flex items-center justify-center gap-2 text-sm text-gray-500"
    >
      <span class="flex h-5 w-5">{KeilaWeb.IconHelper.render_icon(:logo)}</span>
      <span>{@theme.name} · based on Keila</span>
    </footer>
    """
  end
end
