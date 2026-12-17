defmodule KeilaWeb.DeliveryStatusTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo

  import Keila.EventsTestHelper
  import Ecto.Query

  alias Keila.{Events, Polls}
  alias Keila.Mailings.Message
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    %{conn: conn, project: project, user: user}
  end

  defp run_all(schema, worker, field, id) do
    from(n in schema, where: field(n, ^field) == ^id and n.state == :pending)
    |> Keila.Repo.all()
    |> Enum.each(&perform_job(worker, %{"notification_id" => &1.id}))
  end

  defp set_message_status(schema, participant, status) do
    notification =
      Keila.Repo.one!(from(n in schema, where: n.participant_id == ^participant.id))

    Message
    |> Keila.Repo.get!(notification.message_id)
    |> Ecto.Changeset.change(status: status)
    |> Keila.Repo.update!()
  end

  test "event page: status column, filter and marking by hand", %{
    conn: conn,
    project: project,
    user: user
  } do
    {event, [ok, refused, other]} = published_event!(project, 3)
    run_all(Events.Notification, Events.NotificationWorker, :event_id, event.id)
    set_message_status(Events.Notification, ok, :sent)
    set_message_status(Events.Notification, refused, :failed)
    set_message_status(Events.Notification, other, :sent)

    path = Routes.event_path(conn, :show, project.id, event.id)
    html = conn |> get(path) |> html_response(200)
    assert html =~ ~s|data-delivery="sent"|
    assert html =~ ~s|data-delivery="failed"|
    assert html =~ "1 email did not arrive"
    assert html =~ "Mark that the emails do not reach this person?"
    contact_before = contact_of(other)

    conn1 =
      post(conn, Routes.event_path(conn, :mark_delivery, project.id, event.id, other.id), %{
        "failed" => "true"
      })

    assert redirected_to(conn1) =~ path
    marked = Events.get_participant(other.id)
    assert marked.delivery_failed_at
    assert marked.delivery_failed_by == to_string(user.id)
    # The contact itself is not touched.
    assert contact_of(other) == contact_before

    html = conn |> get(path, delivery: "failed") |> html_response(200)
    assert html =~ "Did not arrive (marked)"
    assert html =~ refused_email(refused)
    refute html =~ refused_email(ok)

    post(conn, Routes.event_path(conn, :mark_delivery, project.id, event.id, other.id), %{
      "failed" => "false"
    })

    assert is_nil(Events.get_participant(other.id).delivery_failed_at)

    user_id = to_string(user.id)

    assert [%{actor_type: :user, actor_id: ^user_id}, %{actor_type: :user, actor_id: ^user_id}] =
             event
             |> Events.get_audit_entries()
             |> Enum.filter(&String.starts_with?(&1.action, "delivery"))
  end

  test "poll page: status, filter and marking by hand", %{
    conn: conn,
    project: project,
    user: user
  } do
    {poll, [a, b]} = open_poll!(project)
    set_message_status(Polls.Notification, a, :failed)
    set_message_status(Polls.Notification, b, :sent)

    path = Routes.poll_path(conn, :show, project.id, poll.id)
    html = conn |> get(path) |> html_response(200)
    assert html =~ "1 email did not arrive"
    assert html =~ "Mark that the emails do not reach this person?"
    contact_before = contact_of(b)

    html = conn |> get(path, delivery: "failed") |> html_response(200)
    assert html =~ "poll-person-#{a.id}"
    refute html =~ "poll-person-#{b.id}"
    # The count of missing answers covers the shown people only
    assert html =~ "1 of 1 invited people has not answered yet."

    conn1 =
      post(conn, Routes.poll_path(conn, :mark_delivery, project.id, poll.id, b.id), %{
        "failed" => "true"
      })

    assert redirected_to(conn1) =~ path
    marked = Polls.get_participant(b.id)
    assert marked.delivery_failed_at
    assert marked.delivery_failed_by == to_string(user.id)
    assert contact_of(b) == contact_before
    assert conn |> get(path) |> html_response(200) =~ "2 emails did not arrive"
  end

  test "participants of other events and polls cannot be marked", %{conn: conn, project: project} do
    {event, _} = published_event!(project)
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    {_foreign_event, [foreign]} = published_event!(other)

    assert_error_sent 404, fn ->
      post(conn, Routes.event_path(conn, :mark_delivery, project.id, event.id, foreign.id), %{
        "failed" => "true"
      })
    end

    assert is_nil(Events.get_participant(foreign.id).delivery_failed_at)

    # A participant of another poll in the same project.
    {poll, _} = open_poll!(project)
    {_other_poll, [stranger, _]} = open_poll!(project)

    conn1 =
      post(conn, Routes.poll_path(conn, :mark_delivery, project.id, poll.id, stranger.id), %{
        "failed" => "true"
      })

    assert redirected_to(conn1)
    assert is_nil(Polls.get_participant(stranger.id).delivery_failed_at)

    # The event of a project the user does not belong to.
    {foreign_event, [foreign]} = published_event!(other)

    assert_error_sent 404, fn ->
      post(
        conn,
        Routes.event_path(conn, :mark_delivery, other.id, foreign_event.id, foreign.id),
        %{"failed" => "true"}
      )
    end

    assert is_nil(Events.get_participant(foreign.id).delivery_failed_at)
  end

  defp open_poll!(project) do
    sender = insert!(:mailings_sender, project_id: project.id)
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Next meeting",
        "time_zone" => "Europe/Luxembourg",
        "sender_id" => sender.id,
        "options" => [%{"starts_at" => ~U[2099-03-02 18:00:00Z]}]
      })

    {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    {:ok, 2} = Polls.Mailer.send_invitations(poll)
    run_all(Polls.Notification, Polls.NotificationWorker, :poll_id, poll.id)
    {poll, Polls.get_poll_participants(poll)}
  end

  defp contact_of(participant) do
    Keila.Repo.get!(Keila.Contacts.Contact, participant.contact_id)
  end

  defp refused_email(participant) do
    Keila.Repo.preload(participant, :contact).contact.email
  end
end
