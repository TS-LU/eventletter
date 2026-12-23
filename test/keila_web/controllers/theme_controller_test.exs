defmodule KeilaWeb.ThemeControllerTest do
  use KeilaWeb.ConnCase

  alias Keila.Themes
  @endpoint KeilaWeb.Endpoint

  @svg ~s|<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>|

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    %{conn: conn, project: project}
  end

  test "settings page, saving and the result in the layout", %{conn: conn, project: project} do
    body = html_response(get(conn, Routes.theme_path(conn, :edit, project.id)), 200)
    assert body =~ "Accent colour"
    assert body =~ "Preview"

    conn =
      put(conn, Routes.theme_path(conn, :update, project.id), %{
        "theme" => %{
          "name" => "Example Club",
          "accent_color" => "#1EC8DC",
          "accent_dark_color" => "#1482A0",
          "accent_text_color" => "#111517",
          "heading_font" => "serif",
          "body_font" => ""
        }
      })

    assert redirected_to(conn) == Routes.theme_path(conn, :edit, project.id)

    body = html_response(get(recycle(conn), Routes.event_path(conn, :index, project.id)), 200)
    assert body =~ "--accent-500: 30 200 220"
    assert body =~ "--accent-text: 17 21 23"
    assert body =~ "Example Club"
  end

  test "insufficient contrast is rejected", %{conn: conn, project: project} do
    conn =
      put(conn, Routes.theme_path(conn, :update, project.id), %{
        "theme" => %{"accent_dark_color" => "#ffff00", "accent_text_color" => "#ffffff"}
      })

    assert html_response(conn, 400) =~ "too little contrast"
    assert Themes.get_project_settings(project.id) == nil
  end

  test "logo upload, serving and removal", %{conn: conn, project: project} do
    path = Path.join(System.tmp_dir!(), "logo-#{System.unique_integer([:positive])}.svg")
    File.write!(path, @svg)
    on_exit(fn -> File.rm(path) end)

    upload = %Plug.Upload{path: path, filename: "logo.svg", content_type: "image/svg+xml"}

    conn =
      put(conn, Routes.theme_path(conn, :update, project.id), %{"theme" => %{"logo" => upload}})

    assert redirected_to(conn)

    logo_url = Themes.get_theme(project.id).logo_url
    logo_conn = get(build_conn(), logo_url)
    assert response(logo_conn, 200) == @svg
    assert ["image/svg+xml"] = get_resp_header(logo_conn, "content-type")
    assert ["nosniff"] = get_resp_header(logo_conn, "x-content-type-options")
    assert [csp] = get_resp_header(logo_conn, "content-security-policy")
    assert csp =~ "sandbox"

    body = html_response(get(recycle(conn), Routes.theme_path(conn, :edit, project.id)), 200)
    assert body =~ ~s(src="#{logo_url |> String.replace("&", "&amp;")}")

    conn = delete(recycle(conn), Routes.theme_path(conn, :delete_logo, project.id))
    assert redirected_to(conn)
    assert response(get(build_conn(), "/theme/projects/#{project.id}/logo"), 404)
  end

  test "a file that is no image is rejected", %{conn: conn, project: project} do
    path = Path.join(System.tmp_dir!(), "logo-#{System.unique_integer([:positive])}.html")
    File.write!(path, "<html><body>hi</body></html>")
    on_exit(fn -> File.rm(path) end)

    upload = %Plug.Upload{path: path, filename: "logo.png", content_type: "image/png"}

    previous = Themes.get_project_settings(project.id)

    conn =
      put(conn, Routes.theme_path(conn, :update, project.id), %{
        "theme" => %{"name" => "Changed name", "logo" => upload}
      })

    assert html_response(conn, 400) =~ "PNG or SVG"
    assert Themes.get_project_logo(project.id) == nil
    assert Themes.get_project_settings(project.id) == previous
  end

  test "unknown logos and fonts are 404", %{conn: _conn} do
    assert response(get(build_conn(), "/theme/logo"), 404)
    assert response(get(build_conn(), "/theme/logo-dark"), 404)
    assert response(get(build_conn(), "/theme/projects/invalid/logo"), 404)
    assert response(get(build_conn(), "/theme/fonts/heading.woff2"), 404)
    assert response(get(build_conn(), "/theme/fonts/..%2Fsecret"), 404)
  end

  test "the instance logo for dark mode is served from its file" do
    path = Path.join(System.tmp_dir!(), "theme-dark-#{System.unique_integer([:positive])}.svg")
    File.write!(path, ~s|<svg xmlns="http://www.w3.org/2000/svg"></svg>|)
    previous = Application.get_env(:keila, Themes)

    on_exit(fn ->
      File.rm(path)

      if previous,
        do: Application.put_env(:keila, Themes, previous),
        else: Application.delete_env(:keila, Themes)
    end)

    Application.put_env(:keila, Themes, logo_dark_file: path)
    conn = get(build_conn(), "/theme/logo-dark")

    assert response(conn, 200) =~ "<svg"
    assert ["image/svg+xml" <> _] = get_resp_header(conn, "content-type")
    assert ["nosniff"] = get_resp_header(conn, "x-content-type-options")
  end

  test "public form pages use the project theme and show the logo", %{project: project} do
    {:ok, _} = Themes.update_project_settings(project.id, %{"accent_color" => "#3366cc"})
    {:ok, _} = Themes.put_project_logo(project.id, @svg)

    form =
      insert!(:contacts_form, project_id: project.id, settings: %{captcha_required: false})

    body = html_response(get(build_conn(), "/forms/#{form.public_key}"), 200)
    assert body =~ "--accent-500: 51 102 204"
    assert body =~ ~s(<img src="/theme/projects/#{project.id}/logo)
  end

  test "pages without a project use the instance theme" do
    body = html_response(get(build_conn(), "/auth/login"), 200)
    assert body =~ "--accent-500: 16 185 129"
  end
end
