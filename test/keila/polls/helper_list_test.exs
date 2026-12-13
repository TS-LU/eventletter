defmodule Keila.Polls.HelperListTest do
  use Keila.DataCase, async: false

  alias Keila.Polls
  alias Keila.Polls.{Mailer, Notification}

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{"name" => "Club"})
    {:ok, other} = Keila.Projects.create_project(user.id, %{"name" => "Other"})
    sender = insert!(:mailings_sender, project_id: project.id)
    contacts = for _ <- 1..2, do: insert!(:contact, project_id: project.id)

    day = Date.add(Date.utc_today(), 10)
    start = DateTime.new!(day, ~T[14:00:00], "Etc/UTC")

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "kind" => "helpers",
        "title" => "Summer party",
        "time_zone" => "Etc/UTC",
        "sender_id" => sender.id,
        "anonymous" => "true",
        "options" => [
          %{"label" => "Cake stall", "starts_at" => start, "capacity" => "2"},
          %{"label" => "Clearing up", "starts_at" => DateTime.add(start, 7200), "capacity" => "3"}
        ]
      })

    {:ok, _} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    [helper, idle] = Polls.get_poll_participants(poll)
    [cake, clearing] = poll.options

    {:ok, _} =
      Polls.answer_all(helper, %{to_string(cake.id) => "yes", to_string(clearing.id) => "yes"})

    {:ok, _} =
      Polls.answer_all(idle, %{to_string(cake.id) => "no", to_string(clearing.id) => "no"})

    %{project: project, other: other, poll: poll, helper: helper, day: day}
  end

  defp reminders(poll),
    do:
      Repo.all(
        from(n in Notification, where: n.poll_id == ^poll.id and n.kind == :shift_reminder)
      )

  defp at(date, time), do: DateTime.new!(date, time, "Etc/UTC")

  test "a helper list is never anonymous", %{poll: poll} do
    refute poll.anonymous
  end

  test "reminds helpers once on the day before, from nine", context do
    %{poll: poll, helper: helper, day: day} = context

    assert Mailer.run_reminders(at(Date.add(day, -2), ~T[12:00:00])) == 0
    assert Mailer.run_reminders(at(Date.add(day, -1), ~T[08:45:00])) == 0
    assert Mailer.run_reminders(at(Date.add(day, -1), ~T[09:00:00])) == 1
    assert Mailer.run_reminders(at(Date.add(day, -1), ~T[09:15:00])) == 0

    assert [notification] = reminders(poll)
    assert notification.participant_id == helper.id

    shifts = Mailer.reminder_shifts(notification, poll, helper)
    assert Enum.map(shifts, & &1.label) == ["Cake stall", "Clearing up"]

    content = Keila.Polls.Emails.shift_reminder(poll, helper, shifts)
    assert content.subject == "Tomorrow: Summer party"
    assert content.text_body =~ "Cake stall"
  end

  test "sends nothing for a list without reminders", %{poll: poll, day: day} do
    Repo.update!(Ecto.Changeset.change(poll, reminders_enabled: false))

    assert Mailer.run_reminders(at(Date.add(day, -1), ~T[10:00:00])) == 0
  end

  test "keeps the event it belongs to, only in the same project", context do
    %{project: project, other: other} = context
    attrs = %{"title" => "Summer party", "starts_at" => "2030-06-01T14:00:00Z"}
    {:ok, event} = Keila.Events.create_event(project.id, attrs)
    {:ok, stranger} = Keila.Events.create_event(other.id, attrs)
    {:ok, poll} = Polls.create_poll(project.id, %{"kind" => "helpers", "title" => "x"})

    assert {:error, _changeset} = Polls.update_poll(poll, %{"event_id" => stranger.id})

    assert {:ok, updated} = Polls.update_poll(poll, %{"event_id" => event.id})
    assert updated.event_id == event.id
    assert [%{id: id}] = Polls.helper_lists_of_event(event)
    assert id == poll.id
  end

  test "sends no reminder to a contact who unsubscribed", context do
    %{poll: poll, helper: helper, day: day} = context

    Repo.update_all(from(c in Keila.Contacts.Contact, where: c.id == ^helper.contact_id),
      set: [status: :unsubscribed]
    )

    assert Mailer.run_reminders(at(Date.add(day, -1), ~T[09:00:00])) == 0
    assert reminders(poll) == []
  end
end
