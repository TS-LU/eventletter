defmodule KeilaWeb.LicenceControllerTest do
  use KeilaWeb.ConnCase

  test "names the copyright holders, the missing warranty and the source", %{conn: conn} do
    {conn, _project} = with_login_and_project(conn)
    html = conn |> get(Routes.licence_path(conn, :index)) |> html_response(200)

    assert html =~ "Pentacent"
    assert html =~ "TS-LU"
    assert html =~ "without any warranty"
    assert html =~ "LICENSE.md"
    assert html =~ ~s(href="#{Keila.Instance.source_code_url()}")
  end

  test "needs a sign-in", %{conn: conn} do
    conn = get(conn, Routes.licence_path(conn, :index))

    assert conn.status in [302, 403]
  end
end
