defmodule KeilaWeb.PollsSwitchTest do
  use KeilaWeb.ConnCase, async: false
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    on_exit(fn -> Application.put_env(:keila, :polls_enabled, true) end)
    {conn, project} = with_login_and_project(conn)
    %{conn: conn, project: project}
  end

  test "with the switch off, the menu entry is hidden and poll pages are not found", %{
    conn: conn,
    project: project
  } do
    html = conn |> get(Routes.event_path(conn, :index, project.id)) |> html_response(200)
    assert html =~ Routes.poll_path(conn, :index, project.id)

    Application.put_env(:keila, :polls_enabled, false)

    html = conn |> get(Routes.event_path(conn, :index, project.id)) |> html_response(200)
    refute html =~ Routes.poll_path(conn, :index, project.id)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.poll_path(conn, :index, project.id))
    end

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, "/p/plp_unknown/1/abc")
    end
  end
end
