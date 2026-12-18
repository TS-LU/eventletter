defmodule Keila.Events.RemindersTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  import Keila.EventsTestHelper

  alias Keila.Events
  alias Keila.Events.{Event, Notification, NotificationWorker, ReminderRule, Reminders}
  alias Keila.Mailings.Message

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  defp reminders(event_id) do
    from(n in Notification, where: n.event_id == ^event_id and n.kind == :reminder)
    |> Repo.all()
  end

  defp send_pending(event_id) do
    from(n in Notification, where: n.event_id == ^event_id and n.state == :pending)
    |> Repo.all()
    |> Enum.each(&perform_job(NotificationWorker, %{"notification_id" => &1.id}))
  end

  # The test event starts in 48 hours.
  defp in_hours(hours) do
    DateTime.utc_now() |> DateTime.add(hours * 3600, :second) |> DateTime.truncate(:second)
  end

  test "a rule is due its offset before the start", %{project: project} do
    {event, _} = published_event!(project, 2)
    send_pending(event.id)
    {:ok, rule} = Reminders.add_rule(event, %{"kind" => "before_event", "offset_hours" => "24"})

    assert DateTime.diff(event.starts_at, Reminders.due_at(rule, event)) == 24 * 3600

    # Not due yet
    assert 0 == Reminders.run(in_hours(23))
    assert [] == reminders(event.id)

    # Due: one reminder per participant, repeated runs add nothing
    assert 2 == Reminders.run(in_hours(25))
    assert 0 == Reminders.run(in_hours(26))
    assert [%Notification{dedupe_key: "reminder:" <> _}, _] = reminders(event.id)
    assert_enqueued(worker: NotificationWorker)

    # After the start nothing is written
    {:ok, rule2} = Reminders.add_rule(event, %{"kind" => "before_event", "offset_hours" => "1"})
    assert 0 == Reminders.run(in_hours(49))
    assert Reminders.planned(event) |> Enum.find(&(&1.rule.id == rule2.id)) |> Map.get(:sent) == 0
  end

  test "reminders are sent with the invitation layout", %{project: project} do
    {event, [p]} = published_event!(project)
    send_pending(event.id)
    {:ok, _} = Reminders.add_rule(event, %{"kind" => "before_event", "offset_hours" => "47"})

    assert 1 == Reminders.run(in_hours(2))
    send_pending(event.id)

    assert [%Notification{state: :sent, message_id: message_id}] = reminders(event.id)
    message = Repo.get!(Message, message_id)
    assert message.contact_id == p.contact_id
    assert message.subject == "Reminder: Monthly meeting"
    assert message.text_body =~ Events.reply_url(p)
  end

  test "only_open skips people who replied, also at sending time", %{project: project} do
    {event, [p1, p2, p3]} = published_event!(project, 3)
    send_pending(event.id)

    {:ok, _} =
      Reminders.add_rule(event, %{
        "kind" => "before_event",
        "offset_hours" => "47",
        "only_open" => "true"
      })

    {:ok, _} = Events.reply(p1, :accept)
    assert [%{recipients: 2}] = Reminders.planned(event)
    assert 2 == Reminders.run(in_hours(2))

    # p2 replies after the reminder was written but before it is sent
    {:ok, _} = Events.reply(p2, :decline)
    send_pending(event.id)

    states = reminders(event.id) |> Map.new(&{&1.participant_id, &1.state})
    assert states[p2.id] == :skipped
    assert states[p3.id] == :sent
    refute Map.has_key?(states, p1.id)
  end

  test "people invited after the due time get no reminder", %{project: project} do
    {event, _} = published_event!(project, 2)
    send_pending(event.id)

    # Due 24 hours ago: the invitations were sent after that
    {:ok, _} = Reminders.add_rule(event, %{"kind" => "before_event", "offset_hours" => "72"})
    assert [%{recipients: 0}] = Reminders.planned(event)
    assert 0 == Reminders.run()
    assert [] == reminders(event.id)
  end

  test "deadline rules follow the reply deadline", %{project: project} do
    {event, _} = published_event!(project, 1, %{"reply_deadline" => in_hours(24)})
    send_pending(event.id)
    {:ok, rule} = Reminders.add_rule(event, %{"kind" => "before_deadline", "offset_hours" => "2"})

    assert 0 == Reminders.run(in_hours(21))
    assert 1 == Reminders.run(in_hours(23))

    # Without a deadline the rule never runs
    {event2, _} = published_event!(project)

    {:ok, rule2} =
      Reminders.add_rule(event2, %{"kind" => "before_deadline", "offset_hours" => "2"})

    assert nil == Reminders.due_at(rule2, event2)
    assert [%{due_at: nil}] = Reminders.planned(event2)
    assert 0 == Reminders.run(in_hours(47))
    assert rule.id != rule2.id
  end

  test "a delayed reminder respects the current deadline", %{project: project} do
    {event, _} = published_event!(project, 1, %{"reply_deadline" => in_hours(24)})
    send_pending(event.id)
    {:ok, _} = Reminders.add_rule(event, %{"kind" => "before_deadline", "offset_hours" => "2"})
    assert 1 == Reminders.run(in_hours(23))

    event |> Ecto.Changeset.change(reply_deadline: in_hours(-1)) |> Repo.update!()
    send_pending(event.id)
    assert [%Notification{state: :skipped, message_id: nil}] = reminders(event.id)
  end

  test "moving the event moves its reminders", %{project: project} do
    {event, _} = published_event!(project)
    send_pending(event.id)
    {:ok, _} = Reminders.add_rule(event, %{"kind" => "before_event", "offset_hours" => "24"})

    {:ok, _event} = Events.update_event(event, %{"starts_at" => in_hours(96)}, :system)
    assert 0 == Reminders.run(in_hours(25))
    assert 1 == Reminders.run(in_hours(73))
  end

  test "nothing is sent for drafts, cancelled events or switched off rules", %{project: project} do
    {:ok, draft} =
      Events.create_event(project.id, %{
        "title" => "Draft",
        "starts_at" => in_hours(48),
        "time_zone" => "Europe/Luxembourg"
      })

    {:ok, _} = Reminders.add_rule(draft, %{"kind" => "before_event", "offset_hours" => "47"})
    assert 0 == Reminders.run(in_hours(2))

    {event, _} = published_event!(project)
    send_pending(event.id)
    {:ok, rule} = Reminders.add_rule(event, %{"kind" => "before_event", "offset_hours" => "47"})
    {:ok, _} = Reminders.set_enabled(event, rule.id, false)
    assert 0 == Reminders.run(in_hours(2))

    {:ok, _} = Reminders.set_enabled(event, rule.id, true)
    assert 1 == Reminders.run(in_hours(2))
    {:ok, _} = Events.cancel_event(event, :system, notify: false)
    send_pending(event.id)
    assert [%Notification{state: :skipped}] = reminders(event.id)
  end

  test "rules of the type are copied into new events and duplicates", %{project: project} do
    {:ok, type} = Events.create_type(project.id, %{"name" => "Meeting", "reply_mode" => "opt_in"})
    {:ok, _} = Reminders.add_rule(type, %{"kind" => "before_event", "offset_hours" => "72"})

    {:ok, event} =
      Events.create_event(project.id, %{
        "type_id" => type.id,
        "title" => "With type",
        "starts_at" => in_hours(100),
        "time_zone" => "Europe/Luxembourg"
      })

    assert [%ReminderRule{offset_hours: 72, event_id: event_id, type_id: nil} = rule] =
             Reminders.list_rules(event)

    assert event_id == event.id
    {:ok, _} = Reminders.set_enabled(event, rule.id, false)

    {:ok, copy} = Events.duplicate_event(%Event{} = event)
    assert [%ReminderRule{offset_hours: 72, enabled: false}] = Reminders.list_rules(copy)

    # The type keeps its own rule
    assert [%ReminderRule{enabled: true}] = Reminders.list_rules(type)
  end

  test "rules are validated and belong to their owner", %{project: project} do
    {event, _} = published_event!(project)
    {other, _} = published_event!(project)

    assert {:error, %Ecto.Changeset{}} =
             Reminders.add_rule(event, %{"kind" => "before_event", "offset_hours" => "0"})

    assert {:error, %Ecto.Changeset{}} =
             Reminders.add_rule(event, %{"kind" => "later", "offset_hours" => "5"})

    {:ok, rule} = Reminders.add_rule(event, %{"kind" => "before_event", "offset_hours" => "5"})
    assert {:error, :not_found} = Reminders.delete_rule(other, rule.id)
    assert {:error, :not_found} = Reminders.set_enabled(other, rule.id, false)
    assert :ok = Reminders.delete_rule(event, rule.id)
    assert [] == Reminders.list_rules(event)
  end
end
