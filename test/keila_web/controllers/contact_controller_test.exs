defmodule KeilaWeb.ContactControllerTest do
  use KeilaWeb.ConnCase
  import Phoenix.LiveViewTest
  @endpoint KeilaWeb.Endpoint

  @tag :contact_controller
  test "GET /projects/:p_id/contacts", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    contacts = insert_n!(:contact, 2, fn _ -> %{project_id: project.id} end)

    unsubscribed =
      insert_n!(:contact, 2, fn _ -> %{project_id: project.id, status: :unsubscribed} end)

    unreachable =
      insert_n!(:contact, 2, fn _ -> %{project_id: project.id, status: :unreachable} end)

    conn = get(conn, Routes.contact_path(conn, :index, project.id))
    html_response = html_response(conn, 200)
    assert html_response =~ ~r{Contacts\s*</h1>}
    for contact <- contacts, do: assert(html_response =~ contact.email)
    for contact <- unsubscribed, do: refute(html_response =~ contact.email)
    for contact <- unreachable, do: refute(html_response =~ contact.email)

    conn = get(conn, Routes.contact_path(conn, :index_unsubscribed, project.id))
    html_response = html_response(conn, 200)
    assert html_response =~ ~r{Contacts\s*</h1>}
    for contact <- contacts, do: refute(html_response =~ contact.email)
    for contact <- unsubscribed, do: assert(html_response =~ contact.email)
    for contact <- unreachable, do: refute(html_response =~ contact.email)

    conn = get(conn, Routes.contact_path(conn, :index_unreachable, project.id))
    html_response = html_response(conn, 200)
    assert html_response =~ ~r{Contacts\s*</h1>}
    for contact <- contacts, do: refute(html_response =~ contact.email)
    for contact <- unsubscribed, do: refute(html_response =~ contact.email)
    for contact <- unreachable, do: assert(html_response =~ contact.email)
  end

  @tag :contact_controller
  test "GET /projects/:p_id/contacts empty state", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    conn = get(conn, Routes.contact_path(conn, :index, project.id))
    assert html_response(conn, 200) =~ ~r{Wow, such empty!}
  end

  @tag :contact_controller
  test "GET /projects/:p_id/contacts/new", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    conn = get(conn, Routes.contact_path(conn, :new, project.id))
    assert html_response(conn, 200) =~ ~r{New Contact}
  end

  @tag :contact_controller
  test "POST /projects/:p_id/contacts/new", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    params = params(:contact)
    conn = post(conn, Routes.contact_path(conn, :new, project.id, contact: params))
    assert redirected_to(conn, 302) == Routes.contact_path(conn, :index, project.id)
    conn = get(conn, Routes.contact_path(conn, :index, project.id))
    assert html_response(conn, 200) =~ params["email"]
  end

  @tag :contact_controller
  test "GET /projects/:p_id/contacts/:id", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    contact = insert!(:contact, project_id: project.id)
    conn = get(conn, Routes.contact_path(conn, :edit, project.id, contact.id))

    assert contact.email ==
             conn
             |> html_response(200)
             |> Floki.parse_document!()
             |> Floki.find("h1")
             |> hd()
             |> Floki.text()
  end

  @tag :contact_controller
  test "PUT /projects/:p_id/contacts/:id", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    contact = insert!(:contact, project_id: project.id)

    conn =
      put(
        conn,
        Routes.contact_path(conn, :post_edit, project.id, contact.id,
          contact: %{"email" => "updated@example.com"}
        )
      )

    assert redirected_to(conn, 302) == Routes.contact_path(conn, :index, project.id)
    assert %{email: "updated@example.com"} = Keila.Contacts.get_contact(contact.id)
  end

  @tag :contact_controller
  test "PUT /projects/:p_id/contacts/:id changes status and logs an event", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    contact = insert!(:contact, project_id: project.id, status: :active)

    conn =
      put(
        conn,
        Routes.contact_path(conn, :post_edit, project.id, contact.id,
          contact: %{"email" => contact.email, "status" => "unsubscribed"}
        )
      )

    assert redirected_to(conn, 302) == Routes.contact_path(conn, :index, project.id)
    assert %{status: :unsubscribed} = Keila.Contacts.get_contact(contact.id)

    assert [%{type: :status_change, data: %{"status" => "unsubscribed"}}] =
             Keila.Tracking.get_contact_events(contact.id)
  end

  @tag :contact_controller
  test "DELETE /projects/:p_id/contacts", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    contact = insert!(:contact, project_id: project.id)

    conn =
      delete(
        conn,
        Routes.contact_path(conn, :delete, project.id, %{"contact" => %{"id" => [contact.id]}})
      )

    assert redirected_to(conn, 302) == Routes.contact_path(conn, :index, project.id)
    assert nil == Keila.Contacts.get_contact(contact.id)
  end

  @tag :contact_controller
  test "DELETE /projects/:p_id/contacts with confirmation", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    contact = insert!(:contact, project_id: project.id)

    conn =
      delete(
        conn,
        Routes.contact_path(conn, :delete, project.id, %{
          "contact" => %{"require_confirmation" => "true", "id" => [contact.id]}
        })
      )

    assert html_response(conn, 200) =~ ~r{Delete Contacts\?\s*</h1>}
    assert html_response(conn, 200) =~ "stays in the trash for up to"
    assert contact == Keila.Contacts.get_contact(contact.id)
  end

  @tag :contact_controller
  test "LV /projects/:p_id/import", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    conn = get(conn, Routes.contact_path(conn, :import, project.id))
    assert html_response(conn, 200) =~ ~r{Import Contacts\s*</h1>}

    {:ok, _view, html} = live(conn)
    assert html =~ ~r{Import Contacts\s*</h1>}
  end

  @tag :contact_controller
  test "LV /projects/:p_id/import CSV upload", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    conn = get(conn, Routes.contact_path(conn, :import, project.id))
    {:ok, lv, _html} = live(conn)

    import_file = "test/keila/contacts/import_rfc_4180.csv"

    csv =
      file_input(lv, "#import-form", :csv, [
        %{
          last_modified: 1_594_171_879_000,
          name: "import.csv",
          content: File.read!(import_file),
          size: File.stat!(import_file).size,
          type: "text/csv"
        }
      ])

    assert render_upload(csv, "import.csv") =~ "100%"

    lv
    |> element("#import-form")
    |> render_submit(%{csv: csv})

    # The import runs in a task. Wait for its result before asking the
    # database, or both want the one connection of the test.
    await_text(lv, "You have successfully imported 201 contacts!")
    assert Keila.Contacts.get_project_contacts(project.id) |> Enum.count() == 201
  end

  defp await_text(lv, text, tries \\ 200) do
    html = render(lv)

    cond do
      html =~ text ->
        html

      tries > 0 ->
        Process.sleep(50)
        await_text(lv, text, tries - 1)

      true ->
        flunk("The page never showed: #{text}")
    end
  end

  @tag :contact_controller
  test "GET /projects/:p_id/export CSV export single contact", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    contact = insert!(:contact, project_id: project.id, data: %{"age" => 42})
    conn = get(conn, Routes.contact_path(conn, :export, project.id))
    rows = String.split(response(conn, 200), "\r\n")

    {_, disposition} = List.keyfind(conn.resp_headers, "content-disposition", 0)
    assert disposition == "attachment; filename=\"contacts_#{project.id}.csv\""

    assert rows == [
             "Email,First name,Last name,Data,Status,External ID",
             "#{contact.email},#{contact.first_name},#{contact.last_name},\"{\"\"age\"\":42}\",active,#{contact.external_id}",
             ""
           ]
  end

  @tag :contact_controller
  test "GET /projects/:p_id/export CSV export never writes a formula", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    contact =
      insert!(:contact,
        project_id: project.id,
        first_name: "=SUM(1+1)",
        last_name: "+1",
        external_id: "@x",
        data: nil
      )

    conn = get(conn, Routes.contact_path(conn, :export, project.id))
    [_header, row, ""] = String.split(response(conn, 200), "\r\n")

    assert row == "#{contact.email},'=SUM(1+1),'+1,,active,'@x"
  end

  @tag :contact_controller
  test "GET /projects/:p_id/export CSV export contacts in multiple chunks", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    insert!(:contact, project_id: project.id)
    insert!(:contact, project_id: project.id, status: :unreachable)
    insert!(:contact, project_id: project.id)
    insert!(:contact, project_id: project.id)
    conn = get(conn, Routes.contact_path(conn, :export, project.id))

    assert conn.state == :chunked
    rows = String.split(response(conn, 200), "\r\n")
    assert length(rows) == 6
    # The export has no fixed order
    assert Enum.count(rows, &(&1 =~ ",unreachable,")) == 1
  end

  # Eventletter: no hits and empty tabs are told apart from an empty project
  @tag :contact_controller
  test "search without hits and empty tabs show a notice", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    insert!(:contact, project_id: project.id)

    path =
      Routes.contact_path(conn, :index_unsubscribed, project.id,
        search: "<zz9>",
        sort_by: "email",
        sort_order: "1"
      )

    html = conn |> get(path) |> html_response(200)
    assert html =~ "No contacts found for"
    assert html =~ "&lt;zz9&gt;"
    refute html =~ "<zz9>"

    assert [clear] =
             html |> Floki.parse_document!() |> Floki.find("a:fl-contains('Clear search')")

    assert Floki.attribute(clear, "href") == [
             Routes.contact_path(conn, :index_unsubscribed, project.id,
               sort_by: "email",
               sort_order: "1"
             )
           ]

    html =
      conn
      |> get(Routes.contact_path(conn, :index_unsubscribed, project.id))
      |> html_response(200)

    assert html =~ "No unsubscribed contacts."
    refute html =~ "Wow, such empty!"

    html =
      conn
      |> get(Routes.contact_path(conn, :index_unreachable, project.id))
      |> html_response(200)

    assert html =~ "No unreachable contacts."
  end

  # Eventletter: editing a contact keeps the place in the list
  @tag :contact_controller
  test "editing keeps tab, search, page and sorting", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    contact =
      insert!(:contact, project_id: project.id, status: :unsubscribed, last_name: "Muster")

    context = %{
      "search" => "Must",
      "sort_by" => "last_name",
      "sort_order" => "1",
      "page" => "2"
    }

    list = Routes.contact_path(conn, :index_unsubscribed, project.id, context)

    # Page two holds no hit, so the last page is shown
    document = conn |> get(list) |> html_response(200) |> Floki.parse_document!()

    edit =
      Routes.contact_path(
        conn,
        :edit,
        project.id,
        contact.id,
        Map.put(context, "return", "unsubscribed")
      )

    assert [_, _] = Floki.find(document, "a[href='#{edit}']")

    document = conn |> get(edit) |> html_response(200) |> Floki.parse_document!()
    assert [_] = Floki.find(document, "a[href='#{list}']")
    assert [action] = Floki.attribute(document, "form#form", "action")

    conn = put(conn, action, contact: %{"last_name" => "Musterfrau"})
    assert redirected_to(conn, 302) == list
  end

  @tag :contact_controller
  test "the way back from a contact ignores unknown values", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    contact = insert!(:contact, project_id: project.id)

    path =
      Routes.contact_path(conn, :post_edit, project.id, contact.id, %{
        "return" => "https://example.org",
        "sort_by" => "password",
        "page" => "abc",
        "sort_order" => "7"
      })

    conn = put(conn, path, contact: %{"last_name" => "Muster"})
    assert redirected_to(conn, 302) == Routes.contact_path(conn, :index, project.id)
  end
end
