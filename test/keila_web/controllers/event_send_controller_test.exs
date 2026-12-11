defmodule KeilaWeb.EventSendControllerTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Events
  alias Keila.Events.Notification
  alias Keila.Repo
  import Ecto.Query, only: [where: 2]
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {u1, _u2} = with_seed()
    {conn, project} = with_login_and_project(conn, user: u1)
    sender = insert!(:mailings_sender, project_id: project.id)
    segment = insert!(:contacts_segment, project_id: project.id, name: "Board", filter: %{})

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Board meeting",
        "starts_at" => ~U[2099-03-02 18:30:00Z],
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in",
        "sender_id" => sender.id
      })

    contact = insert!(:contact, project_id: project.id, first_name: "Jane", last_name: "Doe")
    %{conn: conn, project: project, event: event, contact: contact, segment: segment}
  end

  test "added segments are named in the check and the history", %{
    conn: conn,
    project: project,
    event: event,
    contact: contact,
    segment: segment
  } do
    conn =
      post(conn, Routes.event_path(conn, :add_participants, project.id, event.id), %{
        "contact_ids" => [contact.id],
        "segment_ids" => [segment.id]
      })

    assert redirected_to(conn) =~ event.id

    body =
      conn
      |> get(Routes.event_send_path(conn, :new, project.id, event.id, kind: "invitation"))
      |> html_response(200)

    assert body =~ "The invitation goes to 1 person."
    assert body =~ "Jane Doe"
    assert body =~ "Segments: Board"
    assert body =~ ~s(data-check="weekday")

    show =
      html_response(
        get(conn, Routes.event_path(conn, :show, project.id, event.id, tab: :history)),
        200
      )

    assert show =~ "Invitees added: 1 (Board)"
  end

  test "warnings must be confirmed before sending", %{
    conn: conn,
    project: project,
    event: event,
    contact: contact
  } do
    {:ok, event} =
      Events.update_event(event, %{"invitation_text" => "The agenda is attached."}, :system)

    {:ok, 1} = Events.add_participants(event, [contact.id], :system)

    body =
      conn
      |> get(Routes.event_send_path(conn, :new, project.id, event.id))
      |> html_response(200)

    assert body =~ "The text mentions an attachment, but no file is attached."
    assert body =~ "confirm_warnings"

    send = Routes.event_path(conn, :send_invitations, project.id, event.id)
    conn2 = post(conn, send, %{})
    assert redirected_to(conn2) =~ "/send"
    assert Repo.aggregate(Notification, :count) == 0

    conn3 = post(conn, send, %{"confirm_warnings" => "true"})
    assert redirected_to(conn3) =~ event.id
    assert Repo.aggregate(Notification, :count) == 1
  end

  test "without recipients nothing can be sent", %{conn: conn, project: project, event: event} do
    body =
      conn
      |> get(Routes.event_send_path(conn, :new, project.id, event.id))
      |> html_response(200)

    assert body =~ "Nobody is waiting for this email."
    refute body =~ ~s(action="/projects/#{project.id}/events/#{event.id}/send")
  end

  test "remind now goes through the check and reaches people without a reply", %{
    conn: conn,
    project: project,
    event: event,
    contact: contact
  } do
    {:ok, 1} = Events.add_participants(event, [contact.id], :system)
    {:ok, 1} = Events.send_invitations(event, :system)

    show = html_response(get(conn, Routes.event_path(conn, :show, project.id, event.id)), 200)
    assert show =~ ~s(data-test="remind-now")

    body =
      conn
      |> get(Routes.event_send_path(conn, :new, project.id, event.id, kind: "reminder"))
      |> html_response(200)

    assert body =~ "The reminder goes to 1 person without a reply."
    assert body =~ ~s(action="/projects/#{project.id}/events/#{event.id}/remind")

    conn2 = post(conn, Routes.event_path(conn, :remind_now, project.id, event.id), %{})
    assert redirected_to(conn2) =~ event.id
    assert Repo.aggregate(where(Notification, kind: :reminder), :count) == 1

    # A second click on the same day sends nothing.
    conn3 = post(conn, Routes.event_path(conn, :remind_now, project.id, event.id), %{})
    assert redirected_to(conn3) =~ "/send"
    assert Repo.aggregate(where(Notification, kind: :reminder), :count) == 1

    show =
      html_response(
        get(conn, Routes.event_path(conn, :show, project.id, event.id, tab: :history)),
        200
      )

    assert show =~ "Reminders sent by hand: 1"
  end
end
