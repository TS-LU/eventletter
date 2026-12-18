defmodule KeilaWeb.WhatsNewControllerTest do
  use KeilaWeb.ConnCase, async: false
  import Ecto.Query
  alias Keila.WhatsNew

  setup do
    Application.put_env(:keila, WhatsNew, version: "0.3.8")
    on_exit(fn -> Application.delete_env(:keila, WhatsNew) end)
    :ok
  end

  test "the window opens once after an update", %{conn: conn} do
    {_root, user} = with_seed()
    WhatsNew.mark_seen(user.id, "0.3.7")

    conn = with_login(conn, user: user)
    html = html_response(conn, 200)
    assert html =~ "data-whats-new"
    assert html =~ "https://github.com/TS-LU/eventletter/releases/tag/v0.3.8"

    html = conn |> recycle() |> get(Routes.project_path(conn, :index)) |> html_response(200)
    refute html =~ "data-whats-new"
  end

  test "a redirect does not use up the window", %{conn: conn} do
    {_root, user} = with_seed()
    conn = with_login(conn, user: user)
    WhatsNew.mark_seen(user.id, "0.3.7")
    Keila.Repo.delete_all(where(Keila.WhatsNew.SeenVersion, version: "0.3.8"))

    conn = conn |> recycle() |> get(Routes.auth_path(conn, :login))
    assert redirected_to(conn, 302)
    assert WhatsNew.pending(user.id, "en")
  end

  test "a file download does not use up the window", %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    Keila.Repo.delete_all(where(Keila.WhatsNew.SeenVersion, version: "0.3.8"))
    WhatsNew.mark_seen(user.id, "0.3.7")

    conn = conn |> recycle() |> get(Routes.contact_path(conn, :export, project.id))
    assert response(conn, 200)
    refute Enum.any?(get_resp_header(conn, "content-type"), &(&1 =~ "text/html"))
    assert WhatsNew.pending(user.id, "en")
  end

  test "an HTML print page does not use up the window", %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    Keila.Repo.delete_all(where(Keila.WhatsNew.SeenVersion, version: "0.3.8"))
    WhatsNew.mark_seen(user.id, "0.3.7")
    {event, _} = Keila.EventsTestHelper.published_event!(project)
    path = Routes.event_path(conn, :attendance_print, project.id, event.id)
    conn = conn |> recycle() |> get(path)
    refute html_response(conn, 200) =~ "data-whats-new"
    assert WhatsNew.pending(user.id, "en")
    conn = conn |> recycle() |> get(Routes.project_path(conn, :index))
    assert html_response(conn, 200) =~ "data-whats-new"
    refute WhatsNew.pending(user.id, "en")
  end

  test "new users get no window", %{conn: conn} do
    {_root, user} = with_seed()
    conn = with_login(conn, user: user)
    refute html_response(conn, 200) =~ "data-whats-new"
  end

  test "the page lists the notes of all versions", %{conn: conn} do
    conn = with_login(conn)
    html = conn |> get(Routes.whats_new_path(conn, :index)) |> html_response(200)
    assert html =~ "Version 0.3.8"
    assert html =~ "collect campaigns"
  end
end
