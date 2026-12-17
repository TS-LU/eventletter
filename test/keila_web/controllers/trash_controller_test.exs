defmodule KeilaWeb.TrashControllerTest do
  use KeilaWeb.ConnCase

  import ExUnit.CaptureLog

  alias Keila.{Contacts, Trash}
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    %{conn: conn, project: project, user: user}
  end

  defp deleted_contacts!(project, n) do
    contacts = insert_n!(:contact, n, fn _ -> [project_id: project.id] end)
    :ok = Contacts.delete_project_contacts(project.id)
    {contacts, Trash.list(project.id).data}
  end

  test "lists entries with filters and is linked in the menu", %{conn: conn, project: project} do
    {[contact], _} = deleted_contacts!(project, 1)

    html = conn |> get(Routes.trash_path(conn, :index, project.id)) |> html_response(200)
    assert html =~ contact.email
    assert html =~ "without its history"
    assert html =~ ~s|href="#{Routes.trash_path(conn, :index, project.id)}"|
    assert html =~ ~s|data-kind="contact"|

    html =
      conn
      |> get(Routes.trash_path(conn, :index, project.id, kind: "campaign"))
      |> html_response(200)

    refute html =~ contact.email
    assert html =~ ~s|id="trash-empty"|
  end

  test "restores one entry and logs it without content", %{conn: conn, project: project} do
    {[contact], [entry]} = deleted_contacts!(project, 1)
    level = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: level) end)

    log =
      capture_log(fn ->
        conn =
          post(conn, Routes.trash_path(conn, :apply, project.id), %{
            "item" => "restore:#{entry.id}"
          })

        assert redirected_to(conn) == Routes.trash_path(conn, :index, project.id)
        assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "1 item restored"
      end)

    assert log =~ "Trash: user"
    assert log =~ "restored 1 contact"
    refute log =~ contact.email
    assert Contacts.get_contact(contact.id)
  end

  test "shows a clear message when the email address is taken", %{conn: conn, project: project} do
    {[contact], [entry]} = deleted_contacts!(project, 1)
    insert!(:contact, project_id: project.id, email: contact.email)

    conn =
      post(conn, Routes.trash_path(conn, :apply, project.id), %{"item" => "restore:#{entry.id}"})

    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "same email address"
  end

  test "deletes a selection for good", %{conn: conn, project: project} do
    {_contacts, entries} = deleted_contacts!(project, 3)
    ids = entries |> Enum.take(2) |> Enum.map(& &1.id)

    conn =
      post(conn, Routes.trash_path(conn, :apply, project.id), %{
        "action" => "delete",
        "ids" => ids
      })

    assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "2 items deleted for good"
    assert Trash.counts(project.id) == %{contact: 1}
  end

  test "a page beyond the end shows the last page", %{conn: conn, project: project} do
    {[contact], _} = deleted_contacts!(project, 1)

    html =
      conn |> get(Routes.trash_path(conn, :index, project.id, page: 2)) |> html_response(200)

    assert html =~ contact.email
  end

  test "entries of another project cannot be touched", %{conn: conn, project: project} do
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    contact = insert!(:contact, project_id: other.id)
    :ok = Contacts.delete_contact(contact.id)
    [entry] = Trash.list(other.id).data

    # Through the own project the foreign entry is not found.
    post(conn, Routes.trash_path(conn, :apply, project.id), %{"item" => "restore:#{entry.id}"})
    post(conn, Routes.trash_path(conn, :apply, project.id), %{"item" => "delete:#{entry.id}"})
    assert [_] = Trash.list(other.id).data

    # The foreign project itself is not reachable.
    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.trash_path(conn, :index, other.id))
    end
  end

  test "the page for deleting a project says nothing goes to the trash", %{
    conn: conn,
    project: project
  } do
    html = conn |> get(Routes.project_path(conn, :delete, project.id)) |> html_response(200)
    assert html =~ ~s|id="project-delete-trash-note"|
  end
end
