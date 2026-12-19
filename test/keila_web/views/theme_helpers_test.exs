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
    assert html =~ "EventLetter mark"
  end

  test "a logo for dark mode is a second image that the preview can leave out" do
    theme = %{Themes.get_theme(nil) | logo_url: "/theme/logo", logo_dark_url: "/theme/logo-dark"}

    html = render_component(&theme_logo/1, theme: theme, class: "h-11 w-11")
    assert html =~ ~s|data-logo-variant="light"|
    assert html =~ ~s|src="/theme/logo-dark"|
    assert html =~ ~s|data-logo-variant="dark"|

    html = render_component(&theme_logo/1, theme: theme, class: "h-11 w-11", dark_variant: false)
    assert html =~ ~s|data-logo-variant="light"|
    refute html =~ "/theme/logo-dark"
  end

  test "public pages end with the source code link, and the brand only by default" do
    theme = Themes.get_theme(nil)
    html = render_component(&public_brand_footer/1, theme: theme)
    assert html =~ "EventLetter"
    assert html =~ "Source code"
    refute html =~ "Keila"

    theme = %{theme | name: "Example Club"}
    html = render_component(&public_brand_footer/1, theme: theme)
    refute html =~ "Example Club"
    assert html =~ "Source code"
  end

  test "login page names Keila nowhere and keeps a neutral placeholder", %{conn: conn} do
    html = conn |> get(Routes.auth_path(conn, :login)) |> html_response(200)
    refute html =~ "ased on Keila"
    assert html =~ "name@example.org"
    refute html =~ "keila.io"
  end
end
