defmodule KeilaWeb.SenderConnectionCheckTest do
  use KeilaWeb.ConnCase, async: false
  import Phoenix.LiveViewTest

  test "the sender form checks the connection without saving", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, lv, html} = live(conn, Routes.sender_path(conn, :edit, project.id, sender.id))
    assert html =~ "Check connection"

    params = %{
      "name" => "Changed name",
      "from_email" => sender.from_email,
      "config" => %{"type" => "smtp", "smtp_relay" => "127.0.0.1", "smtp_port" => "5432"}
    }

    html =
      lv
      |> form("#form", sender: params)
      |> render_submit(%{"connection_check" => "smtp"})

    # A changed server needs the password again.
    assert html =~ ~s|data-result="password_required"|
    assert Keila.Mailings.get_sender(sender.id).name == sender.name
  end

  test "senders of other projects cannot be opened", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    sender = insert!(:mailings_sender, project_id: other.id)

    assert_error_sent 404, fn ->
      get(conn, Routes.sender_path(conn, :edit, project.id, sender.id))
    end
  end
end
