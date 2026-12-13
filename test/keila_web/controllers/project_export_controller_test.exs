defmodule KeilaWeb.ProjectExportControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    Keila.ExportHelpers.instance_exports("full")
    {root, user} = with_seed()
    {admin_conn, project} = with_login_and_project(conn, user: root)
    {user_conn, user_project} = with_login_and_project(conn, user: user)
    %{admin_conn: admin_conn, project: project, user_conn: user_conn, user_project: user_project}
  end

  test "an administrator downloads a ZIP file", %{admin_conn: conn, project: project} do
    insert!(:contact, project_id: project.id, email: "anna@example.org")
    path = Routes.project_export_path(conn, :show, project.id)
    conn = get(conn, path, %{"purpose" => "proof"})

    assert response_content_type(conn, :zip)
    assert [disposition] = get_resp_header(conn, "content-disposition")
    assert disposition =~ ~r/attachment; filename="eventletter-.*\.zip"/
    assert get_resp_header(conn, "cache-control") == ["no-store"]

    {:ok, files} = :zip.extract(response(conn, 200), [:memory])
    contacts = for {~c"contacts.csv", content} <- files, do: content
    assert [csv] = contacts
    assert csv =~ "anna@example.org"
  end

  test "a normal user gets not found", %{user_conn: conn, user_project: project} do
    assert_error_sent 404, fn ->
      get(conn, Routes.project_export_path(conn, :show, project.id))
    end
  end

  test "the general tab shows the download only to administrators", %{
    admin_conn: admin_conn,
    project: project,
    user_conn: user_conn,
    user_project: user_project
  } do
    link = Routes.project_export_path(admin_conn, :show, project.id)

    assert html_response(
             get(
               admin_conn,
               Routes.project_settings_path(admin_conn, :show, project.id, "general")
             ),
             200
           ) =~ link

    body =
      html_response(
        get(
          user_conn,
          Routes.project_settings_path(user_conn, :show, user_project.id, "general")
        ),
        200
      )

    refute body =~ "export.zip"
  end

  test "no ZIP file while the instance allows numbers only", %{
    admin_conn: conn,
    project: project
  } do
    Keila.ExportHelpers.instance_exports("summary")
    path = Routes.project_export_path(conn, :show, project.id)

    assert redirected_to(get(conn, path, %{"purpose" => "proof"})) =~ "/settings/general"
  end
end
