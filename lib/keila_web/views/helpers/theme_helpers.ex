defmodule KeilaWeb.ThemeHelpers do
  @moduledoc """
  Helpers for applying the theme (ADR 0004) in layouts.

  The theme is resolved from the project of the page: the current project
  in the interface, the project of a public form or event, or the
  `project_id` in the path (unsubscribe links). Other pages use the
  instance theme.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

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
      match?(%{project_id: id} when is_binary(id), assigns[:poll]) -> assigns.poll.project_id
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

  @doc """
  Sets light or dark on `<html>` before the first paint, from the choice stored
  in the browser. Used by the app and the error page.
  """
  def theme_mode_script(assigns) do
    ~H"""
    <script>
      (function () {
        var choice = "auto"
        try {
          choice = window.localStorage.getItem("eventletter-theme") || "auto"
        } catch (_error) {}
        var light =
          choice === "light" ||
          (choice !== "dark" && window.matchMedia("(prefers-color-scheme: light)").matches)
        document.documentElement.dataset.theme = light ? "light" : "dark"
      })()
    </script>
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
  The theme's logo as an image (with a second one for dark mode when set), or the default EventLetter mark. SVG logos
  are only ever shown through `img`, so scripts in them do not run.

  `dark_variant={false}` leaves the dark-mode logo out where the ground is always light.
  `class` sizes the default mark. `img_class` sizes an uploaded logo; give it
  a fixed height and `w-auto` with a `max-w-*` so wide logos keep their
  proportions. Without it, `class` is used for both.
  """
  attr :theme, Theme, required: true
  attr :class, :string, default: "h-10 w-10"
  attr :img_class, :string, default: nil
  attr :dark_variant, :boolean, default: true

  def theme_logo(assigns) do
    ~H"""
    <%= if @theme.logo_url do %>
      <img
        src={@theme.logo_url}
        alt={@theme.name}
        data-brand-logo
        data-logo-variant="light"
        class={["object-contain object-left", @img_class || @class]}
      />
      <%!-- Eventletter: the logo for dark mode, switched by the theme attribute --%>
      <img
        :if={@theme.logo_dark_url && @dark_variant}
        src={@theme.logo_dark_url}
        alt={@theme.name}
        data-brand-logo
        data-logo-variant="dark"
        class={["object-contain object-left", @img_class || @class]}
      />
    <% else %>
      <span class={["flex", @class]}>{KeilaWeb.IconHelper.render_icon(:logo)}</span>
    <% end %>
    """
  end

  @doc """
  The end of public pages: the offer of the source code (AGPL-3.0 section 13)
  and, for the default brand, the EventLetter mark and name.
  """
  attr :theme, Theme, required: true

  def public_brand_footer(assigns) do
    ~H"""
    <footer class="mt-8 flex items-center justify-center gap-2 text-sm text-gray-600">
      <%= if Themes.default_brand?(@theme) do %>
        <span class="flex h-5 w-5">{KeilaWeb.IconHelper.render_icon(:logo)}</span>
        <span>{@theme.name}</span>
        <span aria-hidden="true">·</span>
      <% end %>
      <a
        href={Keila.Instance.source_code_url()}
        class="underline inline-flex items-center min-h-[2.75rem]"
      >
        {dgettext("eventletter", "Source code")}
      </a>
    </footer>
    """
  end
end
