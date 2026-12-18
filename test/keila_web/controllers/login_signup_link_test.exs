defmodule KeilaWeb.LoginSignupLinkTest do
  use KeilaWeb.ConnCase, async: false
  @endpoint KeilaWeb.Endpoint

  setup do
    previous = Application.get_env(:keila, :registration_disabled)
    on_exit(fn -> Application.put_env(:keila, :registration_disabled, previous || false) end)
  end

  test "the login page links to sign-up only while registration is open", %{conn: conn} do
    Application.put_env(:keila, :registration_disabled, false)
    html = conn |> get(Routes.auth_path(conn, :login)) |> html_response(200)
    assert html =~ ~s|href="#{Routes.auth_path(conn, :register)}"|
    reset = build_conn() |> get(Routes.auth_path(conn, :reset)) |> html_response(200)
    assert reset =~ ~s|href="#{Routes.auth_path(conn, :register)}"|

    Application.put_env(:keila, :registration_disabled, true)
    html = build_conn() |> get(Routes.auth_path(conn, :login)) |> html_response(200)
    refute html =~ ~s|href="#{Routes.auth_path(conn, :register)}"|
    reset = build_conn() |> get(Routes.auth_path(conn, :reset)) |> html_response(200)
    refute reset =~ ~s|href="#{Routes.auth_path(conn, :register)}"|
  end
end
