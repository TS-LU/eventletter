defmodule KeilaWeb.ThemeHelpersTest do
  use KeilaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest
  import KeilaWeb.ThemeHelpers

  alias Keila.Themes
  @endpoint KeilaWeb.Endpoint

  test "font faces are rendered as CSS, not as text" do
    theme = %{Themes.get_theme(nil) | heading_font_url: "/theme/fonts/heading.woff2"}
    html = render_component(&theme_font_faces/1, theme: theme)

    assert html =~ "@font-face"
    assert html =~ "/theme/fonts/heading.woff2"
    refute html =~ "Phoenix.HTML.raw"
  end

  test "wide logos get their own size, the default mark keeps its box" do
    theme = %{Themes.get_theme(nil) | logo_url: "/theme/logo", name: "Club"}

    html =
      render_component(&theme_logo/1,
        theme: theme,
        class: "h-11 w-11",
        img_class: "h-16 w-auto max-w-xs"
      )

    assert html =~ ~s|class="object-contain object-left h-16 w-auto max-w-xs"|

    theme = Themes.get_theme(nil)
    html = render_component(&theme_logo/1, theme: theme, class: "h-11 w-11")
    assert html =~ "Eventletter mark"
  end

  test "\"based on Keila\" only for the default brand" do
    theme = Themes.get_theme(nil)
    assert render_component(&based_on_keila/1, theme: theme) =~ "based on Keila"
    assert render_component(&public_brand_footer/1, theme: theme) =~ "based on Keila"

    theme = %{theme | name: "Example Club"}
    refute render_component(&based_on_keila/1, theme: theme) =~ "based on Keila"
    refute render_component(&public_brand_footer/1, theme: theme) =~ "based on Keila"
  end

  test "login page shows the brand line and a neutral placeholder", %{conn: conn} do
    html = conn |> get(Routes.auth_path(conn, :login)) |> html_response(200)
    assert html =~ "based on Keila"
    assert html =~ "name@example.org"
    refute html =~ "keila.io"
  end
end
