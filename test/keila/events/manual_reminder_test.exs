defmodule Keila.Events.ManualReminderTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Events
  alias Keila.Events.{AuditEntry, Notification, NotificationWorker, Reminders, SendCheck}
  alias Keila.Mailings.Message

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "General assembly",
        "starts_at" => ~U[2099-05-04 18:00:00Z],
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in",
        "sender_id" => sender.id
      })

    contacts =
      for {first, last} <- [{"Anna", "Becker"}, {"Ben", "Klein"}, {"Chloé", "Martin"}] do
        insert!(:contact, project_id: project.id, first_name: first, last_name: last)
      end

    {:ok, 3} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    {:ok, 3} = Events.send_invitations(event, :system)
    event = Events.get_project_event(project.id, event.id)

    [anna | _] = Events.get_event_participants(event) |> Enum.sort_by(& &1.contact.first_name)
    {:ok, _} = Events.reply(anna, :accept)

    %{event: event, project: project}
  end

  defp manual_reminders(event) do
    from(n in Notification,
      where: n.event_id == ^event.id and n.kind == :reminder and is_nil(n.reminder_rule_id)
    )
    |> Repo.all()
  end

  test "reminds everyone without a reply, once per day", %{event: event} do
    now = ~U[2099-05-01 09:00:00Z]

    assert [%{contact: %{first_name: "Ben"}}, %{contact: %{first_name: "Chloé"}}] =
             Reminders.manual_recipients(event, now)

    assert {:ok, 2} = Events.remind_now(event, {:user, "nmu_test"}, now)
    assert length(manual_reminders(event)) == 2

    # Same day: nobody is reminded twice.
    assert Reminders.manual_recipients(event, ~U[2099-05-01 20:00:00Z]) == []
    assert {:ok, 0} = Events.remind_now(event, :system, ~U[2099-05-01 20:00:00Z])

    # The next day the reminder can be sent again.
    assert {:ok, 2} = Events.remind_now(event, :system, ~U[2099-05-02 09:00:00Z])
    assert length(manual_reminders(event)) == 4

    actions =
      from(a in AuditEntry,
        where: a.event_id == ^event.id and a.action == "reminders_sent",
        select: a.new_state
      )
      |> Repo.all()

    assert Enum.sort(actions) == ["0", "2", "2"]
  end

  test "a manual reminder is delivered with the reminder layout", %{event: event} do
    {:ok, 2} = Events.remind_now(event, :system)

    for n <- manual_reminders(event) do
      assert :ok = perform_job(NotificationWorker, %{"notification_id" => n.id})
    end

    sent = manual_reminders(event)
    assert Enum.all?(sent, &(&1.state == :sent))
    message = Repo.get!(Message, hd(sent).message_id)
    assert message.subject == "Reminder: General assembly"
  end

  test "a manual reminder no longer applies once the participant replied", %{event: event} do
    now = DateTime.utc_now()
    {:ok, 2} = Events.remind_now(event, :system, now)
    [notification | _] = manual_reminders(event)
    participant = Repo.get!(Events.Participant, notification.participant_id)

    assert Reminders.still_applies?(notification, participant)
    {:ok, participant} = Events.reply(participant, :decline)
    refute Reminders.still_applies?(notification, participant)
  end

  test "the send check counts the people without a reply", %{event: event} do
    check = SendCheck.build(event, :reminder, ~U[2099-05-01 09:00:00Z])
    assert check.kind == :reminder
    assert check.count == 2
    assert SendCheck.sendable?(check)
  end

  test "no manual reminder for a draft", %{project: project} do
    {:ok, draft} =
      Events.create_event(project.id, %{
        "title" => "Draft",
        "starts_at" => ~U[2099-05-04 18:00:00Z],
        "time_zone" => "Europe/Luxembourg"
      })

    assert Reminders.manual_recipients(draft) == []
    assert {:error, :event_closed} = Events.remind_now(draft, :system)
  end
end
