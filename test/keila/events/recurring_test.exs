defmodule Keila.Events.RecurringTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Events
  alias Keila.Events.{Event, Notification, Recurring, Reminders, Series}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    sender = insert!(:mailings_sender, project_id: project.id)
    %{project: project, sender: sender}
  end

  # A local time in Luxembourg as UTC.
  defp lux(date, time) do
    date |> DateTime.new!(time, "Europe/Luxembourg") |> DateTime.shift_zone!("Etc/UTC")
  end

  defp local(%DateTime{} = dt),
    do: dt |> DateTime.shift_zone!("Europe/Luxembourg") |> DateTime.to_naive()

  defp first_monday_from_now do
    today = Date.utc_today()
    Date.add(today, 7 + rem(8 - Date.day_of_week(today), 7))
  end

  defp event!(project, sender, date, attrs \\ %{}) do
    {:ok, event} =
      Events.create_event(
        project.id,
        Map.merge(
          %{
            "title" => "Comité",
            "starts_at" => lux(date, ~T[19:30:00]),
            "ends_at" => lux(date, ~T[21:00:00]),
            "time_zone" => "Europe/Luxembourg",
            "reply_mode" => "opt_out",
            "location" => "Town hall",
            "sender_id" => sender.id,
            "access_code" => "4711",
            "reply_deadline" => lux(Date.add(date, -2), ~T[19:30:00])
          },
          attrs
        )
      )

    event
  end

  test "creates draft occurrences with the same local time up to the horizon", %{
    project: project,
    sender: sender
  } do
    first = first_monday_from_now()
    event = event!(project, sender, first)
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    {:ok, _} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)

    {:ok, series} =
      Recurring.create_series(event, %{"frequency" => "weekly", "horizon_days" => "30"})

    assert %Event{series_id: series_id, occurrence_date: ^first} = Events.get_event(event.id)
    assert series_id == series.id

    [_first | rest] = occurrences = Recurring.list_occurrences(series)
    assert length(occurrences) >= 3

    for occurrence <- rest do
      assert occurrence.state == :draft
      assert is_nil(occurrence.invitations_sent_at)
      assert occurrence.title == "Comité"
      assert occurrence.access_code == "4711"
      assert local(occurrence.starts_at).hour == 19 and local(occurrence.starts_at).minute == 30
      assert DateTime.diff(occurrence.ends_at, occurrence.starts_at) == 90 * 60

      assert Date.diff(
               occurrence.occurrence_date,
               NaiveDateTime.to_date(local(occurrence.reply_deadline))
             ) ==
               2

      assert length(Events.get_event_participants(occurrence)) == 2
    end

    # Nothing was sent
    assert 0 == Repo.aggregate(Notification, :count)
    assert Recurring.to_send(series) |> length() == length(occurrences)

    # Running again creates nothing new
    assert 0 == Recurring.generate(series)
  end

  test "local time stays the same across daylight saving time", %{
    project: project,
    sender: sender
  } do
    # Europe changes to summer time on 28 March 2027
    event = event!(project, sender, ~D[2027-03-22], %{"reply_deadline" => nil})
    {:ok, series} = Recurring.create_series(event, %{"frequency" => "weekly"})
    assert 0 == Recurring.generate(series)

    series = Repo.get!(Series, series.id)
    assert Recurring.generate(series, ~D[2027-03-23]) >= 2

    [before, after_change | _] = Recurring.list_occurrences(series)
    assert local(before.starts_at) == ~N[2027-03-22 19:30:00]
    assert local(after_change.starts_at) == ~N[2027-03-29 19:30:00]
    assert DateTime.diff(after_change.starts_at, before.starts_at) == 7 * 86_400 - 3600
  end

  test "changing the rule replaces future drafts but keeps sent occurrences", %{
    project: project,
    sender: sender
  } do
    event = event!(project, sender, first_monday_from_now())
    contact = insert!(:contact, project_id: project.id)
    {:ok, _} = Events.add_participants(event, [contact.id], :system)
    {:ok, series} = Recurring.create_series(event, %{"frequency" => "weekly"})

    [_, second | _] = Recurring.list_occurrences(series)
    {:ok, _} = Events.send_invitations(second, :system)

    {:ok, series} = Recurring.update_series(series, %{"interval" => "4"})
    dates = series |> Recurring.list_occurrences() |> Enum.map(& &1.occurrence_date)

    assert second.occurrence_date in dates
    assert Date.add(event.occurrence_date || Recurring.local_date(event), 28) in dates
    refute Date.add(Recurring.local_date(event), 14) in dates
  end

  test "a shorter horizon preserves existing dates and the source", %{
    project: project,
    sender: sender
  } do
    event = event!(project, sender, Date.add(first_monday_from_now(), 21))

    {:ok, series} =
      Recurring.create_series(event, %{"frequency" => "weekly", "horizon_days" => 90})

    ids = Enum.map(Recurring.list_occurrences(series), & &1.id)
    assert length(ids) > 1

    {:ok, changed} = Recurring.update_series(series, %{"horizon_days" => 7})
    assert Repo.reload!(changed).source_event_id == event.id
    assert Enum.map(Recurring.list_occurrences(changed), & &1.id) == ids
  end

  test "skipping the source preserves future drafts", %{project: project, sender: sender} do
    first = first_monday_from_now()
    source = event!(project, sender, first)
    params = %{"frequency" => "weekly", "horizon_days" => 30}
    {:ok, series} = Recurring.create_series(source, params)
    source = Events.get_event(source.id)
    {:ok, _} = Recurring.skip_occurrence(source, :system)
    series = Repo.reload!(series)

    assert Recurring.generate(series, Date.add(first, 14)) > 0
    assert %Event{state: :cancelled} = Events.get_event(source.id)
    refute Repo.exists?(Notification)
  end

  test "a source must be replaced before deletion", %{project: project, sender: sender} do
    source = event!(project, sender, first_monday_from_now())
    {:ok, _} = Recurring.create_series(source, %{"frequency" => "weekly"})
    assert {:error, :series_source} = Events.delete_event(Events.get_event(source.id))
    assert Events.get_event(source.id)
  end

  test "skipping and deleting occurrences is remembered", %{project: project, sender: sender} do
    event = event!(project, sender, first_monday_from_now())
    contact = insert!(:contact, project_id: project.id)
    {:ok, _} = Events.add_participants(event, [contact.id], :system)
    {:ok, series} = Recurring.create_series(event, %{"frequency" => "weekly"})

    [_, second, third, fourth | _] = Recurring.list_occurrences(series)

    # A draft is deleted when skipped
    {:ok, _} = Recurring.skip_occurrence(second, {:user, "u"})
    refute Events.get_event(second.id)

    # An occurrence with invitations is cancelled with a notification
    {:ok, _} = Events.send_invitations(third, :system)
    {:ok, _} = Recurring.skip_occurrence(Events.get_event(third.id), {:user, "u"})
    assert %Event{state: :cancelled} = Events.get_event(third.id)

    assert Repo.exists?(
             from(n in Notification, where: n.event_id == ^third.id and n.kind == :cancellation)
           )

    # Deleting a draft by hand also counts as skipped
    {:ok, _} = Events.delete_event(fourth)

    series = Repo.get!(Series, series.id)
    assert 0 == Recurring.generate(series)
    dates = series |> Recurring.list_occurrences() |> Enum.map(& &1.occurrence_date)
    refute second.occurrence_date in dates
    refute fourth.occurrence_date in dates
  end

  test "changes of one occurrence can be applied to the following ones", %{
    project: project,
    sender: sender
  } do
    event = event!(project, sender, first_monday_from_now())
    contact = insert!(:contact, project_id: project.id)
    {:ok, _} = Events.add_participants(event, [contact.id], :system)
    {:ok, series} = Recurring.create_series(event, %{"frequency" => "weekly"})

    [first, second, third | _] = Recurring.list_occurrences(series)
    {:ok, _} = Events.send_invitations(third, :system)

    {:ok, first} =
      Events.update_event(
        first,
        %{
          "location" => "Club house",
          "starts_at" => DateTime.add(first.starts_at, 1800, :second)
        },
        {:user, "u"}
      )

    # Without update_invited, only drafts change
    {:ok, count} = Recurring.apply_to_following(first, {:user, "u"})
    assert count > 0
    assert Events.get_event(second.id).location == "Club house"
    assert local(Events.get_event(second.id).starts_at).minute == 0
    assert local(Events.get_event(second.id).starts_at).hour == 20
    assert Events.get_event(third.id).location == "Town hall"

    {:ok, _} = Recurring.apply_to_following(first, {:user, "u"}, update_invited: true)
    third = Events.get_event(third.id)
    assert third.location == "Club house"

    assert Repo.exists?(
             from(n in Notification, where: n.event_id == ^third.id and n.kind == :update)
           )

    assert Repo.get!(Series, series.id).source_event_id == first.id
  end

  test "registration-only contacts stay with their own date", %{project: project, sender: sender} do
    first = event!(project, sender, first_monday_from_now())
    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Events.add_participants(first, [contact.id], :system)
    contact |> Ecto.Changeset.change(data: %{"registration_only" => "yes"}) |> Repo.update!()

    {:ok, series} = Recurring.create_series(first, %{"frequency" => "weekly"})
    [_, second | _] = Recurring.list_occurrences(series)
    assert Events.get_event_participants(second) == []
    assert Keila.Events.SendCheck.build(first, :invitation).count == 0
    assert {:ok, 0} = Events.send_invitations(first, :system)
  end

  test "new occurrences copy the reminder rules of the source", %{
    project: project,
    sender: sender
  } do
    event = event!(project, sender, first_monday_from_now())
    {:ok, _} = Reminders.add_rule(event, %{kind: "before_event", offset_hours: 24})
    {:ok, off} = Reminders.add_rule(event, %{kind: "before_deadline", offset_hours: 2})
    {:ok, _} = Reminders.set_enabled(event, off.id, false)

    {:ok, series} =
      Recurring.create_series(event, %{"frequency" => "weekly", "horizon_days" => "30"})

    [_first | rest] = Recurring.list_occurrences(series)
    assert rest != []

    for occurrence <- rest do
      rules =
        Reminders.list_rules(occurrence) |> Enum.map(&{&1.kind, &1.offset_hours, &1.enabled})

      assert Enum.sort(rules) == [{:before_deadline, 2, false}, {:before_event, 24, true}]
    end
  end

  test "a stale event cannot start a second series", %{project: project, sender: sender} do
    event = event!(project, sender, first_monday_from_now())
    params = %{"frequency" => "weekly"}
    assert {:ok, series} = Recurring.create_series(event, params)
    assert {:error, :already_in_series} = Recurring.create_series(event, params)

    assert Repo.all(from s in Series, where: s.source_event_id == ^event.id, select: s.id) == [
             series.id
           ]
  end

  test "validation", %{project: project, sender: sender} do
    event = event!(project, sender, first_monday_from_now())

    assert {:error, %Ecto.Changeset{}} =
             Recurring.create_series(event, %{"frequency" => "weekly", "interval" => "0"})

    assert {:error, %Ecto.Changeset{}} =
             Recurring.create_series(event, %{"frequency" => "daily"})

    {:ok, _} = Recurring.create_series(event, %{"frequency" => "weekly"})

    assert {:error, :already_in_series} =
             Recurring.create_series(Events.get_event(event.id), %{"frequency" => "weekly"})
  end
end
