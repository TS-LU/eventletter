defmodule Keila.Polls.RetentionTest do
  # Not async: the log is captured and one test adds a trigger.
  use Keila.DataCase, async: false
  import ExUnit.CaptureLog

  alias Keila.Mailings.{Message, MessageAttachment}
  alias Keila.{Polls, ProjectSettings}
  alias Keila.Polls.{Notification, Participant, Poll, Retention, RetentionWorker, Vote}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project, user: user}
  end

  defp at(days), do: DateTime.utc_now(:second) |> DateTime.add(days, :day)

  defp poll!(project, people, attrs \\ %{}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Next board meeting",
            "options" => [%{"starts_at" => at(10)}, %{"starts_at" => at(11)}]
          },
          attrs
        )
      )

    contacts = insert_n!(:contact, people, fn _ -> [project_id: project.id] end)
    if people > 0, do: {:ok, _} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, _} = Polls.open_poll(poll)
    Polls.get_poll(poll.id)
  end

  defp answer!(poll, answers) do
    poll
    |> Polls.get_poll_participants()
    |> Enum.zip(answers)
    |> Enum.each(fn {participant, answers} ->
      ids = Enum.map(poll.options, &to_string(&1.id))
      {:ok, _} = Polls.answer(participant, ids |> Enum.zip(answers) |> Map.new())
    end)
  end

  defp close!(poll) do
    {:ok, _} = Polls.close_poll(poll)
    Polls.get_poll(poll.id)
  end

  defp set!(poll, changes) do
    Repo.update_all(from(p in Poll, where: p.id == ^poll.id), set: changes)
    Polls.get_poll(poll.id)
  end

  defp period!(project, months) do
    {:ok, _} =
      project.id
      |> ProjectSettings.get_or_new()
      |> Ecto.Changeset.change(poll_retention_months: months)
      |> Repo.insert_or_update()
  end

  defp people(poll),
    do: Repo.aggregate(from(p in Participant, where: p.poll_id == ^poll.id), :count)

  defp delete_after(poll), do: Retention.status(poll).delete_after

  # Deleted at the time, not a second before
  defp assert_due(poll, time) do
    assert delete_after(poll) == time
    assert Retention.purge(DateTime.add(time, -1, :second)) == 0
    assert people(poll) > 0
    assert Retention.purge(time) == 1
    assert people(poll) == 0
    assert Polls.get_poll(poll.id).answers_deleted_at == time
  end

  describe "the period of the project" do
    test "new projects start with twelve months", %{project: project} do
      assert ProjectSettings.get_or_new(project.id).poll_retention_months == 12
    end

    test "nothing is deleted without one", %{project: project} do
      poll = project |> poll!(1) |> close!()

      period!(project, nil)
      refute Retention.status(poll)
      assert Retention.purge(at(20_000)) == 0

      # A project from before the setting existed, without any settings
      Repo.delete!(ProjectSettings.get_or_new(project.id))
      refute Retention.status(poll)
      assert Retention.purge(at(20_000)) == 0
      assert people(poll) == 1
    end
  end

  describe "the start of the period" do
    test "when the poll was closed", %{project: project} do
      poll = project |> poll!(1, %{"closes_at" => at(9)}) |> close!()
      assert_due(poll, DateTime.shift(poll.closed_at, month: 12))
    end

    test "the end of a poll that nobody has closed", %{project: project} do
      period!(project, 1)
      poll = poll!(project, 1, %{"closes_at" => at(5)})
      assert_due(poll, DateTime.shift(poll.closes_at, month: 1))

      assert %{state: :closed, closed_at: closed_at} = Polls.get_poll(poll.id)
      assert closed_at == poll.closes_at
    end

    test "the end, also when the poll was closed later", %{project: project} do
      poll = project |> poll!(1, %{"closes_at" => at(5)}) |> close!() |> set!(closed_at: at(40))
      assert_due(poll, DateTime.shift(poll.closes_at, month: 12))
    end

    test "the last answer of a poll without an end", %{project: project} do
      poll = poll!(project, 2)
      answer!(poll, [["yes", "no"], ["no", "yes"]])
      [one, two] = Polls.get_poll_participants(poll)

      for {participant, days} <- [{one, -3}, {two, -30}] do
        Repo.update_all(from(p in Participant, where: p.id == ^participant.id),
          set: [answered_at: at(days)]
        )
      end

      last = Repo.get!(Participant, one.id).answered_at
      assert_due(poll, DateTime.shift(last, month: 12))
    end

    test "the last invitation or the opening while nobody has answered", %{project: project} do
      poll = project |> poll!(2) |> set!(opened_at: at(-100))
      assert delete_after(poll) == DateTime.shift(poll.opened_at, month: 12)

      [one, _two] = Polls.get_poll_participants(poll)
      invited_at = at(-50)

      Repo.update_all(from(p in Participant, where: p.id == ^one.id),
        set: [invited_at: invited_at]
      )

      assert_due(poll, DateTime.shift(invited_at, month: 12))
    end

    test "an anonymous poll without an end only when it is closed", %{project: project} do
      poll = poll!(project, 1, %{"anonymous" => true})
      answer!(poll, [["yes", "no"]])
      assert %{months: 12, delete_after: nil} = Retention.status(poll)
      assert Retention.purge(at(20_000)) == 0

      poll = close!(poll)
      assert_due(poll, DateTime.shift(poll.closed_at, month: 12))
    end

    test "a helper list not before its last shift", %{project: project} do
      period!(project, 1)

      shift = %{
        "starts_at" => at(100),
        "ends_at" => DateTime.add(at(100), 2, :hour),
        "label" => "Bar",
        "capacity" => 2
      }

      poll =
        project
        |> poll!(1, %{"kind" => "helpers", "options" => [shift], "closes_at" => at(5)})
        |> close!()

      assert_due(poll, DateTime.shift(hd(poll.options).ends_at, month: 1))
    end

    test "never for drafts and open date polls", %{project: project} do
      {:ok, draft} =
        Polls.create_poll(project.id, %{"title" => "x", "options" => [%{"starts_at" => at(1)}]})

      {:ok, open} =
        Polls.create_poll(project.id, %{"title" => "y", "options" => [%{"starts_at" => at(1)}]})

      {:ok, _} = Polls.Open.make_open(open)
      set!(open, state: :closed, closed_at: at(-1))

      refute Retention.status(draft)
      refute Retention.status(open)
      assert Retention.purge(at(20_000)) == 0
    end
  end

  describe "what stays" do
    test "the poll, the chosen date and the numbers", %{project: project} do
      poll = poll!(project, 3, %{"allow_remarks" => true})
      answer!(poll, [["yes", "no"], ["yes", "maybe"]])
      [a, _b] = poll.options
      {:ok, _} = Polls.close_poll(poll, a.id)
      poll = Polls.get_poll(poll.id)

      shown = fn poll ->
        {Polls.totals(poll), Polls.participant_counts([poll]), Polls.best_options([poll]),
         Polls.counted_option_ids(poll), Polls.counts_shown?(poll)}
      end

      before = shown.(poll)
      assert {%{}, %{}, _, _, true} = before
      assert Retention.purge(at(400)) == 1

      poll = Polls.get_poll(poll.id)
      assert shown.(poll) == before
      assert Polls.participant_counts([poll])[poll.id].total == 3
      assert poll.chosen_option_id == a.id
      assert poll.title == "Next board meeting"
      assert length(poll.options) == 2
      assert Repo.aggregate(Vote, :count) == 0
      assert Repo.aggregate(Notification, :count) == 0

      # Done once
      refute Retention.status(poll)
      assert Retention.purge(at(800)) == 0
    end

    test "of an anonymous poll only the numbers that could be shown", %{project: project} do
      enough = poll!(project, 3, %{"anonymous" => true, "closes_at" => at(9)})
      few = poll!(project, 2, %{"anonymous" => true, "closes_at" => at(9)})
      answer!(enough, List.duplicate(["yes", "no"], 3))
      answer!(few, List.duplicate(["yes", "no"], 2))

      # Both are still running, so nothing could be shown before
      assert Polls.totals(Polls.get_poll(enough.id)) == %{}
      assert Retention.purge(at(400)) == 2

      [enough, few] = Enum.map([enough, few], &Polls.get_poll(&1.id))
      assert Polls.totals(enough)[to_string(hd(enough.options).id)].yes == 3
      assert Polls.totals(few) == %{}
      assert few.final_counts["options"] == %{}
      refute Polls.counts_shown?(few)
    end

    test "contacts and the event made from the poll", %{project: project, user: user} do
      poll = poll!(project, 1)
      answer!(poll, [["yes", "no"]])
      {:ok, _} = Polls.close_poll(poll, hd(poll.options).id)
      {:ok, event} = poll.id |> Polls.get_poll() |> Polls.create_event(user)
      contacts = Repo.aggregate(Keila.Contacts.Contact, :count)

      assert Retention.purge(at(400)) == 1
      assert Keila.Events.get_event(event.id)
      assert Polls.get_poll(poll.id).event_id == event.id
      assert Repo.aggregate(Keila.Contacts.Contact, :count) == contacts
    end

    test "a copy of the poll starts afresh", %{project: project} do
      poll = project |> poll!(1) |> close!()
      assert Retention.purge(at(400)) == 1
      {:ok, copy} = poll.id |> Polls.get_poll() |> Polls.copy_poll()
      assert %{answers_deleted_at: nil, final_counts: nil} = Polls.get_poll(copy.id)
    end
  end

  defp email!(poll, participant, kind, status) do
    message =
      Repo.insert!(%Message{
        project_id: poll.project_id,
        contact_id: participant.contact_id,
        recipient_email: "ada@example.org",
        recipient_name: "Ada",
        subject: "Reminder: #{poll.title}",
        text_body: "Hello Ada",
        html_body: "<p>Hello Ada</p>",
        headers: %{"X-Test" => "Ada"},
        status: status
      })

    Repo.insert!(%MessageAttachment{
      message_id: message.id,
      filename: "date.ics",
      content_type: "text/calendar",
      data: "BEGIN"
    })

    Repo.insert!(%Notification{
      project_id: poll.project_id,
      poll_id: poll.id,
      participant_id: participant.id,
      message_id: message.id,
      kind: kind,
      state: :sent,
      dedupe_key: "#{kind}:#{participant.id}"
    })

    message.id
  end

  defp assert_erased(id) do
    message = Repo.get!(Message, id)
    assert %{recipient_email: nil, recipient_name: nil, subject: nil} = message
    assert %{text_body: nil, html_body: nil, headers: headers} = message
    assert headers == %{}
    refute Repo.exists?(from(a in MessageAttachment, where: a.message_id == ^id))
    message
  end

  test "the emails no longer tell who was invited or reminded", %{project: project} do
    poll = project |> poll!(2) |> close!()
    other = poll!(project, 1, %{"closes_at" => at(5000)})
    [one, two] = Polls.get_poll_participants(poll)
    [three] = Polls.get_poll_participants(other)

    sent = email!(poll, one, :reminder, :sent)
    waiting = email!(poll, two, :reminder, :queued)
    kept = email!(other, three, :invitation, :sent)

    assert Retention.purge(at(400)) == 1
    assert assert_erased(sent).status == :sent
    assert %{status: :failed, failed_at: %DateTime{}} = assert_erased(waiting)
    assert Repo.get!(Message, kept).recipient_email == "ada@example.org"
  end

  test "neither do those to a person who is taken off the list", %{project: project} do
    poll = poll!(project, 3)
    [one, two, three] = Polls.get_poll_participants(poll)
    sent = email!(poll, one, :invitation, :sent)
    waiting = email!(poll, two, :invitation, :queued)
    kept = email!(poll, three, :invitation, :sent)

    for person <- [one, two], do: :ok = Polls.remove_participant(poll, person.id)
    assert assert_erased(sent).status == :sent
    assert assert_erased(waiting).status == :failed

    # Somebody who has answered stays, and so does the email
    answer!(poll, [["yes", "no"]])
    assert {:error, :answered} = Polls.remove_participant(poll, three.id)
    assert Repo.get!(Message, kept).subject
  end

  test "neither do those of a poll that is deleted from the trash", %{project: project} do
    [by_hand, expired, restored] =
      for _ <- 1..3 do
        poll = project |> poll!(1) |> close!()
        id = poll |> email!(hd(Polls.get_poll_participants(poll)), :invitation, :sent)
        :ok = Polls.delete_poll(poll)
        [entry] = Repo.all(from(e in Keila.Trash.Entry, order_by: [desc: e.id], limit: 1))
        assert Repo.get!(Message, id).subject
        {id, entry.id}
      end

    {:ok, _} = Keila.Trash.restore(project.id, elem(restored, 1))
    assert Keila.Trash.delete(project.id, [elem(by_hand, 1)]) == [:poll]
    assert_erased(elem(by_hand, 0))
    assert Repo.get!(Message, elem(expired, 0)).subject

    assert Keila.Trash.purge_expired(at(400)) == 1
    assert_erased(elem(expired, 0))
    assert Repo.get!(Message, elem(restored, 0)).subject
  end

  test "the statistics of a dossier keep the poll", %{project: project} do
    poll = poll!(project, 3)
    [one, two, three] = Polls.get_poll_participants(poll)

    Repo.update_all(from(p in Participant, where: p.id in ^[one.id, two.id]),
      set: [invited_at: at(-1)]
    )

    # The third person answered without an invitation
    answers = Map.new(poll.options, &{to_string(&1.id), "yes"})
    for person <- [one, three], do: {:ok, _} = Polls.answer(person, answers)
    close!(poll)

    numbers = fn ->
      [row] = Keila.DossierStats.polls([Polls.get_poll(poll.id)])
      Map.delete(row, :poll)
    end

    before = numbers.()
    assert %{invited: 2, answered: 1, rate: 50.0} = before
    assert Retention.purge(at(400)) == 1
    assert numbers.() == before
  end

  test "a poll in the trash is left alone and deleted after it was restored", %{project: project} do
    poll = project |> poll!(1) |> close!()
    :ok = Polls.delete_poll(poll)
    assert Retention.purge(at(400)) == 0

    %{data: [%{id: id}]} = Keila.Trash.list(project.id)
    entry = Repo.get!(Keila.Trash.Entry, id)
    # An entry from before the update knows neither column
    tables =
      for table <- entry.snapshot["tables"] do
        Map.update!(table, "rows", fn rows ->
          Enum.map(rows, &Map.drop(&1, ["answers_deleted_at", "final_counts"]))
        end)
      end

    snapshot = %{entry.snapshot | "tables" => tables}
    entry |> Ecto.Changeset.change(snapshot: snapshot) |> Repo.update!()

    {:ok, _} = Keila.Trash.restore(project.id, entry.id)
    assert people(poll) == 1
    assert Retention.purge(at(400)) == 1
    assert people(poll) == 0
  end

  test "a failing poll does not hold up the others and is caught up", %{project: project} do
    [broken, fine] = for _ <- 1..2, do: project |> poll!(1) |> close!()

    Repo.query!("""
    CREATE FUNCTION refuse_delete() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF OLD.poll_id = #{raw_id(broken)} THEN RAISE EXCEPTION 'secret name'; END IF;
      RETURN OLD;
    END $$
    """)

    Repo.query!("""
    CREATE TRIGGER refuse_delete BEFORE DELETE ON poll_participants
    FOR EACH ROW EXECUTE FUNCTION refuse_delete()
    """)

    log = capture_log(fn -> assert Retention.purge(at(400)) == 1 end)
    assert log =~ "#{broken.id} could not be deleted: Postgrex.Error"
    refute log =~ "secret name"
    assert {people(broken), people(fine)} == {1, 0}
    refute Polls.get_poll(broken.id).answers_deleted_at
    assert Retention.overdue_count(at(400)) == 1

    Repo.query!("DROP TRIGGER refuse_delete ON poll_participants")
    assert Retention.purge(at(401)) == 1
    assert Retention.overdue_count(at(400)) == 0
  end

  defp raw_id(poll) do
    {:ok, id} = Ecto.Type.dump(Poll.Id, poll.id)
    id
  end

  test "the job deletes and is planned every day", %{project: project} do
    poll = project |> poll!(1) |> close!() |> set!(closed_at: at(-370))
    assert Retention.overdue_count() == 1

    log = capture_log(fn -> assert :ok = RetentionWorker.perform(%Oban.Job{}) end)
    refute log =~ "past their deletion date"
    assert people(poll) == 0

    crontab = Application.fetch_env!(:keila, Oban)[:plugins] |> Keyword.get(Oban.Cron, [])
    assert crontab == [] or Enum.any?(crontab[:crontab], &(elem(&1, 1) == RetentionWorker))
  end
end
