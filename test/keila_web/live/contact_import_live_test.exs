defmodule KeilaWeb.ContactImportLiveTest do
  use KeilaWeb.ConnCase
  import Phoenix.LiveViewTest
  @endpoint KeilaWeb.Endpoint

  @notice "Please choose the file again."

  test "a lost file selection is named until a new file is chosen", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    {:ok, lv, html} = live(conn, Routes.contact_path(conn, :import, project.id))
    refute html =~ @notice

    assert render_hook(lv, "selection_lost") =~ @notice

    file =
      file_input(lv, "#import-form", :csv, [
        %{name: "contacts.csv", content: "Email\nnew@example.org\n", type: "text/csv"}
      ])

    html = render_upload(file, "contacts.csv")
    refute html =~ @notice
    assert html =~ ~s(data-selected="true")
  end
end
