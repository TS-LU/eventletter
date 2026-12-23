defmodule Keila.Events.CalendarFileTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  import Keila.EventsTestHelper

  alias Keila.Events

  alias Keila.Events.{
    CalendarFile,
    EmailPreview,
    Event,
    EventMessages,
    Ics,
    Notification,
    NotificationWorker,
    Participant
  }

  alias Keila.Mailings.{DeliveryWorker, Message}

  @meeting "https://meet.example.org/room"

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  # Creates the messages that wait, without sending anything.
  defp run_all(event) do
    from(n in Notification, where: n.event_id == ^event.id and n.state == :pending)
    |> Repo.all()
    |> Enum.each(&perform_job(NotificationWorker, %{"notification_id" => &1.id}))
  end

  defp message(kind) do
    n = Repo.one!(from(n in Notification, where: n.kind == ^kind))
    Repo.get!(Message, n.message_id)
  end

  defp files(message) do
    {:ok, files} = Events.message_attachments(message.id)
    files
  end

  defp calendar(message) do
    assert [file] = Enum.filter(files(message), &(&1.content_type == "text/calendar"))
    assert file.filename == "event.ics"
    unfold(file.data)
  end

  # Unfolds lines folded after 75 octets (RFC 5545, section 3.1).
  defp unfold(ics), do: String.replace(ics, "\r\n ", "")

  defp uid(ics), do: ics |> then(&Regex.run(~r/^UID:(.+)\r$/m, &1)) |> List.last()
  defp sequence(ics), do: ics |> then(&Regex.run(~r/^SEQUENCE:(\d+)\r$/m, &1)) |> List.last()

  test "the invitation carries the event as a calendar file", %{project: project} do
    {event, _} =
      published_event!(project, 1, %{
        "title" => "Général; Assembly, 2030",
        "starts_at" => ~U[2030-11-14 18:30:00Z],
        "ends_at" => ~U[2030-11-14 20:00:00Z],
        "online_meeting_url" => @meeting,
        "access_code" => "4711"
      })

    run_all(event)
    message = message(:invitation)
    ics = calendar(message)

    assert String.starts_with?(ics, "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n")
    assert String.ends_with?(ics, "END:VEVENT\r\nEND:VCALENDAR\r\n")
    assert ics =~ "METHOD:PUBLISH\r\n"
    assert ics =~ "SUMMARY:Général\\; Assembly\\, 2030\r\n"
    assert ics =~ "DTSTART:20301114T183000Z\r\n"
    assert ics =~ "DTEND:20301114T200000Z\r\n"
    assert ics =~ "LOCATION:Town hall\r\n"
    assert ics =~ @meeting
    assert ics =~ "STATUS:CONFIRMED\r\n"

    # Neither the code nor anything about the person is in the file
    refute ics =~ "4711"
    refute ics =~ "ATTENDEE"
    refute ics =~ "@example"

    assert message.text_body =~ "Attached:\n- event.ics"
    assert message.html_body =~ "<li>event.ics</li>"
  end

  test "it arrives in the email that is sent, after the PDF files", %{project: project} do
    {event, _} = published_event!(project)
    path = Path.join(System.tmp_dir!(), "agenda-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "%PDF-1.4\nagenda")
    on_exit(fn -> File.rm(path) end)

    {:ok, _} = Events.add_attachment(event, %{path: path, filename: "agenda.pdf"}, :system)
    run_all(event)
    message = message(:invitation)

    assert Enum.map(files(message), & &1.filename) == ["agenda.pdf", "event.ics"]
    assert message.text_body =~ "Attached:\n- agenda.pdf\n- event.ics"

    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    message |> Ecto.Changeset.change(status: :queued, sender_id: sender.id) |> Repo.update!()

    assert :ok = perform_job(DeliveryWorker, %{"message_id" => message.id})
    assert_received {:email, email}
    assert [%{filename: "agenda.pdf"}, %{filename: "event.ics"} = file] = email.attachments
    assert file.content_type == "text/calendar"
    assert file.data =~ "BEGIN:VEVENT"
  end

  test "an update moves the same entry and a cancellation cancels it", %{project: project} do
    {event, _} = published_event!(project, 1, %{"online_meeting_url" => @meeting})
    run_all(event)

    {:ok, event} =
      Events.update_event(event, %{"starts_at" => ~U[2031-01-10 18:00:00Z]}, :system)

    {:ok, 1} = Events.send_updates(event, :system)
    run_all(event)
    {:ok, event} = Events.cancel_event(event, :system)
    run_all(event)

    [invitation, update, cancellation] =
      Enum.map([:invitation, :update, :cancellation], &calendar(message(&1)))

    assert update =~ "DTSTART:20310110T180000Z"
    assert cancellation =~ "STATUS:CANCELLED\r\n"
    refute cancellation =~ @meeting
    assert message(:cancellation).text_body =~ "- event.ics"

    assert uid(invitation) == uid(update)
    assert uid(invitation) == uid(cancellation)

    sequences = Enum.map([invitation, update, cancellation], &String.to_integer(sequence(&1)))
    assert sequences == sequences |> Enum.uniq() |> Enum.sort()
  end

  test "the stored file stays as it was sent when the event changes", %{project: project} do
    {event, _} = published_event!(project)
    run_all(event)
    before = calendar(message(:invitation))
    {:ok, _} = Events.update_event(event, %{"location" => "Park"}, :system)
    assert calendar(message(:invitation)) == before
  end

  test "which emails carry the file" do
    for kind <- [:invitation, :update, :reminder, :promoted, :confirmation, :cancellation] do
      assert CalendarFile.attached?(kind, %Participant{state: :accepted}), to_string(kind)
    end

    for kind <- [:invitation, :update, :reminder, :confirmation] do
      refute CalendarFile.attached?(kind, %Participant{state: :waitlisted}), to_string(kind)
    end

    # The entry can come from the invitation
    assert CalendarFile.attached?(:cancellation, %Participant{state: :waitlisted})
    refute CalendarFile.attached?({:message, %{}}, %Participant{state: :accepted})
  end

  test "a person on the waiting list gets no file", %{project: project} do
    {event, [p]} = published_event!(project)
    run_all(event)
    p |> Ecto.Changeset.change(state: :waitlisted) |> Repo.update!()
    {:ok, event} = Events.update_event(event, %{"location" => "Park"}, :system)
    {:ok, 1} = Events.send_updates(event, :system)
    run_all(event)

    assert files(message(:update)) == []
    refute message(:update).text_body =~ "event.ics"
  end

  test "a message written by the organisers stays without the file", %{project: project} do
    {event, _} = published_event!(project)
    run_all(event)

    {:ok, draft} =
      EventMessages.create_message(event, %{
        "subject" => "Parking",
        "body" => "Behind the hall",
        "group" => "open"
      })

    {:ok, 1} = EventMessages.send_message(event, draft, :system, true)
    run_all(event)
    assert files(message(:message)) == []
  end

  test "preview and test email show the same", %{project: project} do
    {event, _} = published_event!(project)
    {:ok, preview} = EmailPreview.render(event, :invitation)
    assert preview.html_body =~ "<li>event.ics</li>"

    assert :ok = EmailPreview.send_test(event, :invitation, "me@example.org")
    message = Repo.one!(from(m in Message, where: m.recipient_email == "me@example.org"))
    assert calendar(message) =~ "UID:#{event.id}@"
  end

  test "an event that was cancelled and then archived is still cancelled" do
    event = %Event{
      id: "ev_1",
      title: "Meeting",
      starts_at: ~U[2030-06-01 18:00:00Z],
      time_zone: "Europe/Luxembourg",
      state: :archived
    }

    assert Ics.build(event) =~ "STATUS:CONFIRMED"
    cancelled = %{event | cancelled_at: ~U[2030-05-01 18:00:00Z]}
    assert Ics.build(cancelled) =~ "STATUS:CANCELLED"
  end

  test "the file of a cancelled event has no link to the online meeting, also when archived" do
    event = %Event{
      id: "ev_1",
      title: "Meeting",
      starts_at: ~U[2030-06-01 18:00:00Z],
      time_zone: "Europe/Luxembourg",
      online_meeting_url: "https://meet.example.org/abc",
      state: :archived
    }

    participant = %Keila.Events.Participant{state: :accepted}

    assert Ics.build_for(event, participant) =~ "meet.example.org"
    cancelled = %{event | cancelled_at: ~U[2030-05-01 18:00:00Z]}
    refute Ics.build_for(cancelled, participant) =~ "meet.example.org"
    refute Ics.build_for(%{cancelled | state: :cancelled}, participant) =~ "meet.example.org"
  end
end
