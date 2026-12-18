defmodule Keila.Events.EventMessagesTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  import Keila.EventsTestHelper

  alias Keila.Events
  alias Keila.Events.{AuditEntry, EventMessages, Notification, NotificationWorker}
  alias Keila.Mailings.{Message, MessageAttachment}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))

    # Four invitees: one accepted, one declined, two without a reply.
    {event, [p1, p2, _p3, _p4] = participants} = published_event!(project, 4)
    {:ok, _} = Events.reply(p1, :accept)
    {:ok, _} = Events.reply(p2, :decline)

    %{project: project, event: event, participants: participants}
  end

  defp pdf_upload(name) do
    path = Path.join(System.tmp_dir!(), "message-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "%PDF-1.4 minutes")
    on_exit(fn -> File.rm(path) end)
    %{path: path, filename: name}
  end

  defp message_notifications(event) do
    from(n in Notification, where: n.event_id == ^event.id and n.kind == :message)
    |> Repo.all()
  end

  test "groups: coming, without a reply, not declined, declined", %{event: event} do
    assert %{accepted: 1, open: 2, not_declined: 3, declined: 1} =
             EventMessages.group_counts(event)
  end

  test "a draft is checked, sent once to its group and recorded", %{event: event} do
    {:ok, message} =
      EventMessages.create_message(event, %{
        "group" => "not_declined",
        "subject" => "New place",
        "body" => "We meet in the small hall."
      })

    check = EventMessages.check(event, message)
    assert check.count == 3
    assert Keila.Events.SendCheck.sendable?(check)

    assert {:ok, 3} = EventMessages.send_message(event, message, {:user, "nmu_test"}, false)
    assert length(message_notifications(event)) == 3

    assert {:error, :message_sent} = EventMessages.update_message(message, %{"body" => "Changed"})
    assert {:error, :message_sent} = EventMessages.delete_message(message)
    assert Repo.reload!(message).body == message.body

    # A sent message cannot be sent or changed again.
    message = EventMessages.get_message(event, message.id)
    assert message.state == :sent and message.sent_count == 3
    assert {:error, :message_sent} = EventMessages.send_message(event, message, :system, false)
    assert {:error, :message_sent} = EventMessages.update_message(message, %{"subject" => "x"})
    assert length(message_notifications(event)) == 3

    assert [%AuditEntry{old_state: "not_declined", new_state: "3"}] =
             Repo.all(from(a in AuditEntry, where: a.action == "message_sent"))
  end

  test "the email has the organiser's text and the PDF, without reply button", %{event: event} do
    {:ok, message} =
      EventMessages.create_message(
        event,
        %{"group" => "accepted", "subject" => "Minutes", "body" => "The minutes are attached."},
        pdf_upload("minutes.pdf")
      )

    {:ok, 1} = EventMessages.send_message(event, message, :system, false)
    [notification] = message_notifications(event)
    assert :ok = perform_job(NotificationWorker, %{"notification_id" => notification.id})

    notification = Repo.reload!(notification)
    assert notification.state == :sent
    sent = Repo.get!(Message, notification.message_id)
    assert sent.subject == "Minutes"
    assert sent.text_body =~ "The minutes are attached."
    assert sent.text_body =~ "Town hall"
    [p1 | _] = Events.get_event_participants(event)
    refute sent.text_body =~ Events.reply_url(p1)
    refute sent.text_body =~ "/e/"

    assert [%MessageAttachment{filename: "minutes.pdf"}] =
             Repo.all(from(a in MessageAttachment, where: a.message_id == ^sent.id))

    assert {:ok, [%Swoosh.Attachment{filename: "minutes.pdf"}]} =
             Events.message_attachments(sent.id)
  end

  test "a person who left the group meanwhile is skipped", %{
    event: event,
    participants: [_p1, _p2, p3, _p4]
  } do
    {:ok, message} =
      EventMessages.create_message(event, %{
        "group" => "open",
        "subject" => "Please reply",
        "body" => "We need numbers."
      })

    {:ok, 2} = EventMessages.send_message(event, message, :system, false)
    {:ok, _} = Events.reply(p3, :accept)

    for n <- message_notifications(event) do
      perform_job(NotificationWorker, %{"notification_id" => n.id})
    end

    states = message_notifications(event) |> Enum.map(& &1.state) |> Enum.sort()
    assert states == [:sent, :skipped]
  end

  test "a mentioned but missing file needs a confirmation", %{event: event} do
    {:ok, message} =
      EventMessages.create_message(event, %{
        "group" => "accepted",
        "subject" => "Minutes",
        "body" => "Die Unterlagen sind im Anhang."
      })

    assert Keila.Events.SendCheck.warnings?(EventMessages.check(event, message))
    assert {:error, :check_failed} = EventMessages.send_message(event, message, :system, false)
    assert {:ok, 1} = EventMessages.send_message(event, message, :system, true)
  end

  test "only PDF files", %{event: event} do
    path = Path.join(System.tmp_dir!(), "message-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "not a pdf")
    on_exit(fn -> File.rm(path) end)

    assert {:error, :not_a_pdf} =
             EventMessages.create_message(
               event,
               %{"group" => "accepted", "subject" => "S", "body" => "B"},
               %{path: path, filename: "x.pdf"}
             )
  end

  test "the preview and the test email use the message", %{event: event} do
    {:ok, message} =
      EventMessages.create_message(
        event,
        %{"group" => "accepted", "subject" => "Parking", "body" => "Park behind the hall."},
        pdf_upload("map.pdf")
      )

    assert {:ok, %{subject: "Parking", html_body: html}} =
             Keila.Events.EmailPreview.render(event, {:message, message})

    assert html =~ "Park behind the hall."

    assert :ok =
             Keila.Events.EmailPreview.send_test(event, {:message, message}, "me@example.org")

    test_message = Repo.one!(from(m in Message, where: m.recipient_email == "me@example.org"))
    assert test_message.subject == "[Test] Parking"

    assert [%MessageAttachment{filename: "map.pdf"}] =
             Repo.all(from(a in MessageAttachment, where: a.message_id == ^test_message.id))

    # The test email changes neither the outbox nor the message.
    assert message_notifications(event) == []
    assert EventMessages.get_message(event, message.id).state == :draft
  end
end
