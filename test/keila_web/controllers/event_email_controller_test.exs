defmodule KeilaWeb.EventEmailControllerTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo

  import Ecto.Query

  alias Keila.Events
  alias Keila.Events.{Notification, Participant}
  alias Keila.Mailings.Message
  alias Keila.Repo
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {u1, u2} = with_seed()
    {conn, project} = with_login_and_project(conn, user: u1)
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Board meeting",
        "starts_at" => ~U[2099-03-02 18:30:00Z],
        "time_zone" => "Europe/Luxembourg",
        "location" => "Clubhouse",
        "reply_mode" => "opt_out",
        "invitation_text" => "Dear members, the agenda follows.",
        "sender_id" => sender.id
      })

    contact =
      insert!(:contact, project_id: project.id, first_name: "Jane", email: "jane@example.org")

    {:ok, 1} = Events.add_participants(event, [contact.id], :system)
    %{conn: conn, project: project, event: event, contact: contact, other_user: u2}
  end

  test "preview shows the invitation for the first invited contact", %{
    conn: conn,
    project: project,
    event: event
  } do
    body = html_response(get(conn, preview_path(conn, project, event)), 200)
    assert body =~ "Email preview"
    assert body =~ "Board meeting"
    assert body =~ "Dear members, the agenda follows."
    assert body =~ "Jane"
  end

  test "preview of the reminder and the phone width", %{
    conn: conn,
    project: project,
    event: event
  } do
    path = preview_path(conn, project, event, kind: "reminder", width: "phone")
    body = html_response(get(conn, path), 200)
    assert body =~ "Reminder: Board meeting"
    assert body =~ "max-width: 390px"
  end

  test "preview without sender asks for one", %{conn: conn, project: project, event: event} do
    {:ok, event} = Events.update_event(event, %{"sender_id" => nil}, :system)
    body = html_response(get(conn, preview_path(conn, project, event)), 200)
    assert body =~ "Please choose a sender for this event first."
  end

  test "test email goes to the organiser only and changes nothing", %{
    conn: conn,
    project: project,
    event: event,
    contact: contact
  } do
    user = conn.assigns.current_user
    before = Repo.all(Participant)

    conn =
      post(conn, Routes.event_email_path(conn, :test, project.id, event.id), %{
        "kind" => "invitation"
      })

    assert redirected_to(conn) =~ "/email-preview"

    assert [message] = Repo.all(from(m in Message, where: m.project_id == ^project.id))
    assert message.recipient_email == user.email
    assert is_nil(message.contact_id)
    assert message.subject == "[Test] Invitation: Board meeting"
    refute message.recipient_email == contact.email
    refute message.html_body =~ "/e/#{Repo.one(from(p in Participant, select: p.id))}"

    assert Repo.all(Participant) == before
    assert Repo.aggregate(Notification, :count) == 0
  end

  test "events of other projects are not found", %{event: event, other_user: other_user} do
    {conn2, other} = with_login_and_project(build_conn(), user: other_user)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn2, Routes.event_email_path(conn2, :show, other.id, event.id))
    end
  end

  defp preview_path(conn, project, event, params \\ []),
    do: Routes.event_email_path(conn, :show, project.id, event.id, params)
end
