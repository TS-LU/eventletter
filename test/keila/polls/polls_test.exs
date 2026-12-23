defmodule Keila.PollsTest do
  use Keila.DataCase, async: true

  alias Keila.Polls
  alias Keila.Polls.{Poll, Vote}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project, user: user}
  end

  # The statement the migration runs once on the data that exists already.
  defp remark_cleanup_sql do
    module = Keila.Repo.Migrations.ParticipantsClearRemarksOnContactDelete

    unless Code.ensure_loaded?(module) do
      "priv/repo/migrations/*_participants_clear_remarks_on_contact_delete.exs"
      |> Path.wildcard()
      |> Enum.each(&Code.require_file/1)
    end

    module.cleanup_sql()
  end

  defp at(days, hour) do
    DateTime.utc_now()
    |> DateTime.add(days * 86_400, :second)
    |> DateTime.truncate(:second)
    |> Map.merge(%{hour: hour, minute: 0, second: 0})
  end

  defp poll!(project, attrs \\ %{}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Next board meeting",
            "time_zone" => "Europe/Luxembourg",
            "options" => [
              %{"starts_at" => at(10, 18)},
              %{"starts_at" => at(11, 18), "ends_at" => at(11, 20)},
              %{"starts_at" => at(12, 0), "all_day" => true}
            ]
          },
          attrs
        )
      )

    poll
  end

  defp open_with!(project, n, attrs \\ %{}) do
    poll = poll!(project, attrs)
    contacts = insert_n!(:contact, n, fn _ -> [project_id: project.id] end)
    {:ok, ^n} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    {poll, Polls.get_poll_participants(poll)}
  end

  defp ids(poll), do: Enum.map(poll.options, &to_string(&1.id))

  describe "polls and options" do
    test "options are kept in order and limited to 20", %{project: project} do
      poll = Polls.get_poll(poll!(project).id)

      assert [%{position: 0}, %{position: 1, ends_at: %DateTime{}}, %{all_day: true}] =
               poll.options

      options = for day <- 1..21, do: %{"starts_at" => at(day, 18)}

      assert {:error, changeset} =
               Polls.create_poll(project.id, %{"title" => "x", "options" => options})

      assert {"can be at most %{count}", _} = changeset.errors[:options]
    end

    test "validates title, time zone, end time and language", %{project: project} do
      assert {:error, changeset} =
               Polls.create_poll(project.id, %{
                 "title" => "",
                 "time_zone" => "Mars/Base",
                 "language" => "xx",
                 "options" => [%{"starts_at" => at(2, 18), "ends_at" => at(2, 17)}]
               })

      assert changeset.errors[:title]
      assert changeset.errors[:time_zone]
      assert changeset.errors[:language]
      [option] = changeset.changes.options
      assert option.errors[:ends_at]
    end

    test "a poll without options cannot be opened", %{project: project} do
      poll = poll!(project, %{"options" => []})
      assert {:error, :no_options} = Polls.open_poll(poll)
    end

    test "anonymity can only change in drafts", %{project: project} do
      {poll, _} = open_with!(project, 1)
      {:ok, poll} = Polls.update_poll(poll, %{"anonymous" => true, "title" => "Renamed"})
      assert poll.title == "Renamed"
      refute poll.anonymous
    end

    test "polls of other projects are not returned", %{project: project, user: user} do
      poll = poll!(project)
      {:ok, other} = Keila.Projects.create_project(user.id, params(:project))
      assert Polls.get_project_poll(project.id, poll.id)
      refute Polls.get_project_poll(other.id, poll.id)
      refute Polls.get_poll("garbage")
    end

    test "contacts of other projects are not added", %{project: project, user: user} do
      poll = poll!(project)
      {:ok, other} = Keila.Projects.create_project(user.id, params(:project))
      contact = insert!(:contact, project_id: other.id)
      assert {:ok, 0} = Polls.add_participants(poll, [contact.id])

      own = insert!(:contact, project_id: project.id)
      assert {:ok, 1} = Polls.add_participants(poll, [own.id])
      assert {:ok, 0} = Polls.add_participants(poll, [own.id])
    end
  end

  describe "answers" do
    test "answering, changing and clearing answers", %{project: project} do
      {poll, [p]} = open_with!(project, 1)
      [a, b, c] = ids(poll)

      assert {:ok, p} = Polls.answer(p, %{a => "yes", b => "maybe", c => "no"})
      assert p.answered_at
      assert Polls.answers_of(p) == %{a => :yes, b => :maybe, c => :no}

      assert {:ok, p} = Polls.answer(p, %{a => "no", c => ""})
      assert Polls.answers_of(p) == %{a => :no, b => :maybe}
      assert Repo.aggregate(Vote, :count) == 2
    end

    test "answering all dates saves dates without a choice as no", %{project: project} do
      {poll, [p]} = open_with!(project, 1)
      [a, b, c] = ids(poll)

      assert {:ok, p} = Polls.answer_all(p, %{a => "yes", b => ""})
      assert Polls.answers_of(p) == %{a => :yes, b => :no, c => :no}

      assert {:error, :invalid_answer} = Polls.answer_all(p, %{a => "perhaps"})
      assert {:error, :invalid_answer} = Polls.answer_all(p, nil)
    end

    test "organisers enter answers for someone", %{project: project} do
      {poll, [p1, p2]} = open_with!(project, 2, %{"allow_remarks" => true})
      [a, b, c] = ids(poll)

      assert {:ok, p1} = Polls.enter_answers(poll, p1, %{a => "yes"}, remark: " after 8 pm ")
      assert p1.entered_by_organiser
      assert p1.answered_at
      assert p1.remark == "after 8 pm"
      assert Polls.answers_of(p1) == %{a => :yes, b => :no, c => :no}

      # The person's own answer removes the mark
      assert {:ok, p1} = Polls.answer_all(p1, %{a => "maybe"})
      refute p1.entered_by_organiser
      assert p1.remark == "after 8 pm"

      {other, [foreign]} = open_with!(project, 1)
      assert {:error, :not_found} = Polls.enter_answers(poll, foreign, %{})
      assert {:error, :not_found} = Polls.enter_answers(other, p2, %{})
      {:ok, _} = Polls.close_poll(poll)
      assert {:error, :poll_closed} = Polls.enter_answers(poll, p2, %{a => "yes"})
    end

    test "no answers entered by organisers in anonymous polls", %{project: project} do
      {poll, [p]} = open_with!(project, 1, %{"anonymous" => true})
      assert {:error, :anonymous} = Polls.enter_answers(poll, p, %{})
    end

    test "remarks are kept only when allowed", %{project: project} do
      {poll, [p]} = open_with!(project, 1, %{"allow_remarks" => true})
      [a | _] = ids(poll)
      long = String.duplicate("x", 250)

      assert {:ok, p} = Polls.answer_all(p, %{a => "yes"}, remark: long)
      assert String.length(p.remark) == Polls.remark_length()

      assert {:ok, p} = Polls.answer_all(p, %{a => "yes"})
      assert String.length(p.remark) == Polls.remark_length()

      assert {:ok, p} = Polls.answer_all(p, %{a => "yes"}, remark: "  ")
      assert is_nil(p.remark)

      {poll2, [p2]} = open_with!(project, 1)
      assert {:ok, p2} = Polls.answer_all(p2, %{hd(ids(poll2)) => "yes"}, remark: "hello")
      assert is_nil(p2.remark)

      {poll3, [p3]} = open_with!(project, 1, %{"anonymous" => true, "allow_remarks" => true})
      refute Polls.remarks?(poll3)
      assert {:ok, p3} = Polls.answer_all(p3, %{hd(ids(poll3)) => "yes"}, remark: "hello")
      assert is_nil(p3.remark)
    end

    test "a deleted contact takes the remark with it, the answers stay", %{project: project} do
      {poll, [p1, p2]} = open_with!(project, 2, %{"allow_remarks" => true})
      [a | _] = ids(poll)
      {:ok, p1} = Polls.answer_all(p1, %{a => "yes"}, remark: "after 8 pm")
      {:ok, p2} = Polls.answer_all(p2, %{a => "yes"}, remark: "bring cake")

      :ok = Keila.Contacts.delete_contact(p1.contact_id)

      deleted = Keila.Repo.get!(Keila.Polls.Participant, p1.id)
      assert is_nil(deleted.contact_id)
      assert is_nil(deleted.remark)
      assert deleted.link_version == p1.link_version + 1
      assert Polls.answers_of(deleted)[a] == :yes

      assert Keila.Repo.get!(Keila.Polls.Participant, p2.id).remark == "bring cake"

      :ok = Keila.Contacts.delete_project_contacts(project.id)
      assert is_nil(Keila.Repo.get!(Keila.Polls.Participant, p2.id).remark)
    end

    test "the update removes remarks of contacts deleted earlier", %{project: project} do
      {poll, [p1, p2]} = open_with!(project, 2, %{"allow_remarks" => true})
      [a | _] = ids(poll)
      {:ok, p1} = Polls.answer_all(p1, %{a => "yes"}, remark: "left behind")
      {:ok, p2} = Polls.answer_all(p2, %{a => "yes"}, remark: "still here")

      # The state before this release: no contact, but the remark is there.
      :ok = Keila.Contacts.delete_contact(p1.contact_id)

      Keila.Repo.get!(Keila.Polls.Participant, p1.id)
      |> Ecto.Changeset.change(remark: "left behind")
      |> Keila.Repo.update!()

      Keila.Repo.query!(remark_cleanup_sql())

      assert is_nil(Keila.Repo.get!(Keila.Polls.Participant, p1.id).remark)
      assert Keila.Repo.get!(Keila.Polls.Participant, p2.id).remark == "still here"
    end

    test "unknown options and values are rejected", %{project: project} do
      {poll, [p]} = open_with!(project, 1)
      [a | _] = ids(poll)
      other = Polls.get_poll(poll!(project).id) |> ids() |> hd()

      assert {:error, :invalid_answer} = Polls.answer(p, %{a => "perhaps"})
      assert {:error, :invalid_answer} = Polls.answer(p, %{other => "yes"})
      assert Polls.answers_of(p) == %{}
    end

    test "no answers after closing, after the closing time or in drafts", %{project: project} do
      {poll, [p]} = open_with!(project, 1)
      [a | _] = ids(poll)
      {:ok, _} = Polls.close_poll(poll)
      assert {:error, :poll_closed} = Polls.answer(p, %{a => "yes"})

      past = DateTime.utc_now() |> DateTime.add(-60, :second) |> DateTime.truncate(:second)
      {poll, [p]} = open_with!(project, 1, %{"closes_at" => past})
      assert {:error, :poll_closed} = Polls.answer(p, %{hd(ids(poll)) => "yes"})

      poll = poll!(project)
      contact = insert!(:contact, project_id: project.id)
      {:ok, 1} = Polls.add_participants(poll, [contact.id])
      [p] = Polls.get_poll_participants(poll)

      assert {:error, :poll_closed} =
               Polls.answer(p, %{hd(ids(Polls.get_poll(poll.id))) => "yes"})
    end

    test "a pending response cannot put a remark back after deletion", %{project: project} do
      {poll, [person]} = open_with!(project, 1, %{"allow_remarks" => true})
      :ok = Keila.Contacts.delete_contact(person.contact_id)

      assert {:error, :removed} =
               Polls.answer_all(person, %{hd(ids(poll)) => "yes"}, remark: "late")

      assert is_nil(Polls.get_participant(person.id).remark)
      assert Polls.answers_of(person) == %{}
    end

    test "deleted contacts can no longer answer", %{project: project} do
      {poll, [p]} = open_with!(project, 1)
      Repo.delete!(p.contact)
      p = Polls.get_participant(p.id)
      assert {:error, :removed} = Polls.answer(p, %{hd(ids(poll)) => "yes"})
    end

    test "totals, best option and answers by person", %{project: project} do
      {poll, [p1, p2, p3]} = open_with!(project, 3)
      [a, b, c] = ids(poll)

      {:ok, _} = Polls.answer(p1, %{a => "yes", b => "yes", c => "no"})
      {:ok, _} = Polls.answer(p2, %{a => "maybe", b => "yes"})
      {:ok, _} = Polls.answer(p3, %{a => "yes", b => "maybe"})

      totals = Polls.totals(poll)
      assert totals[a] == %{yes: 2, maybe: 1, no: 0}
      assert totals[b] == %{yes: 2, maybe: 1, no: 0}
      assert totals[c] == %{yes: 0, maybe: 0, no: 1}
      assert Enum.sort(Polls.best_option_ids(totals)) == Enum.sort([a, b])

      people = Polls.answers_by_person(poll)
      assert length(people) == 3

      assert {_, %{^a => :yes, ^b => :yes, ^c => :no}} =
               Enum.find(people, &(elem(&1, 0).id == p1.id))
    end

    test "no best option without yes or maybe", %{project: project} do
      {poll, [p]} = open_with!(project, 1)
      assert Polls.best_option_ids(Polls.totals(poll)) == []
      {:ok, _} = Polls.answer(p, %{hd(ids(poll)) => "no"})
      assert Polls.best_option_ids(Polls.totals(poll)) == []
    end

    test "anonymous polls do not link answers to people", %{project: project} do
      {poll, [p1, p2, p3]} = open_with!(project, 3, %{"anonymous" => true})
      [a, b, _] = ids(poll)

      {:ok, p1} = Polls.answer(p1, %{a => "yes"})
      {:ok, _} = Polls.answer(p2, %{a => "no", b => "yes"})
      {:ok, p1} = Polls.answer(p1, %{a => "maybe"})
      {:ok, _} = Polls.answer(p3, %{a => "no"})

      assert p1.answered_at
      assert Polls.answers_of(p1) == %{a => :maybe}
      assert Polls.answers_by_person(poll) == []

      votes = Repo.all(Vote)
      assert length(votes) == 4
      assert Enum.all?(votes, &(is_nil(&1.participant_id) and is_binary(&1.ballot_key)))

      {:ok, poll} = Polls.close_poll(poll)
      assert Polls.totals(poll)[a] == %{yes: 0, maybe: 1, no: 2}
    end

    test "closing with a chosen option", %{project: project} do
      {poll, _} = open_with!(project, 1)
      [a | _] = ids(poll)

      assert {:error, :unknown_option} = Polls.close_poll(poll, "plo_unknown")
      assert {:ok, %Poll{state: :closed, chosen_option_id: chosen}} = Polls.close_poll(poll, a)
      assert to_string(chosen) == a
      refute Polls.accepts_answers?(Polls.get_poll(poll.id))
    end
  end

  describe "personal links" do
    test "valid, tampered and revoked links", %{project: project} do
      {_poll, [p]} = open_with!(project, 1)
      hmac = Polls.answer_link_hmac(p.id, p.link_version)

      assert {:ok, %{id: id}} = Polls.verify_answer_link(p.id, "1", hmac)
      assert id == p.id
      assert :error = Polls.verify_answer_link(p.id, "1", hmac <> "x")
      assert :error = Polls.verify_answer_link(p.id, "2", hmac)
      assert :error = Polls.verify_answer_link("garbage", "1", hmac)

      {:ok, _} = Polls.revoke_answer_link(p)
      assert :error = Polls.verify_answer_link(p.id, "1", hmac)
      assert {:ok, _} = Polls.verify_answer_link(p.id, "2", Polls.answer_link_hmac(p.id, 2))

      # A link for an event participant is not valid for a poll and vice versa
      refute hmac == Keila.Events.reply_link_hmac(p.id, 1)
      assert Polls.answer_url(p) =~ "/p/#{p.id}/1/"
    end
  end

  describe "organiser actions" do
    test "list hides archived polls and counts participants", %{project: project} do
      {poll, [p1, _p2]} = open_with!(project, 2)
      {:ok, _} = Polls.answer(p1, %{hd(ids(poll)) => "yes"})

      assert [listed] = Polls.list_project_polls(project.id)
      assert listed.id == poll.id
      assert %{total: 2, answered: 1} = Polls.participant_counts([listed])[poll.id]

      {:ok, closed} = Polls.close_poll(poll)
      {:ok, _} = Polls.archive_poll(closed)
      assert [] = Polls.list_project_polls(project.id)
      assert [%Poll{state: :archived}] = Polls.list_project_polls(project.id, archived: true)
    end

    test "preview leaves out people who are already invited", %{project: project} do
      poll = poll!(project)
      [c1, c2] = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
      {:ok, 1} = Polls.add_participants(poll, [c1.id])

      segment = insert!(:contacts_segment, project_id: project.id, filter: %{})
      assert [contact] = Polls.preview_invitees(poll, [segment.id])
      assert contact.id == c2.id
    end

    test "only people without an answer can be removed", %{project: project} do
      {poll, [p1, p2]} = open_with!(project, 2)
      {:ok, _} = Polls.answer(p1, %{hd(ids(poll)) => "no"})

      assert {:error, :answered} = Polls.remove_participant(poll, p1.id)
      assert :ok = Polls.remove_participant(poll, p2.id)
      assert {:error, :not_found} = Polls.remove_participant(poll, p2.id)
      assert [%{id: id}] = Polls.get_poll_participants(poll)
      assert id == p1.id
    end

    test "a running poll cannot be deleted and only closed polls archived", %{project: project} do
      draft = poll!(project)
      assert {:error, :invalid_state} = Polls.archive_poll(draft)
      assert :ok = Polls.delete_poll(draft)
      assert is_nil(Polls.get_poll(draft.id))

      {open, _} = open_with!(project, 1)
      assert {:error, :invalid_state} = Polls.delete_poll(open)
      # Also when it was read before it was opened
      assert {:error, :invalid_state} = Polls.delete_poll(%{open | state: :draft})
      {:ok, closed} = Polls.close_poll(open)
      assert :ok = Polls.delete_poll(closed)
    end

    test "creates the event from the chosen date with all invitees", %{project: project} do
      {poll, [p1, _p2]} = open_with!(project, 2, %{"location" => "Club house"})
      [a, b | _] = ids(poll)
      {:ok, _} = Polls.answer(p1, %{a => "no", b => "yes"})

      assert {:error, :no_chosen_option} = Polls.create_event(poll, :system)

      {:ok, closed} = Polls.close_poll(poll, b)
      assert {:ok, event} = Polls.create_event(closed, :system)

      option = Enum.find(poll.options, &(to_string(&1.id) == b))
      assert event.title == poll.title
      assert event.location == "Club house"
      assert event.starts_at == option.starts_at
      assert event.ends_at == option.ends_at
      assert event.state == :draft
      assert length(Keila.Events.get_event_participants(event)) == 2

      closed = Polls.get_poll(poll.id)
      assert closed.event_id == event.id
      assert {:error, :event_exists} = Polls.create_event(closed, :system)
    end
  end

  describe "fixing the date" do
    test "closes the poll, creates the event and informs the invitees", %{project: project} do
      sender = insert!(:mailings_sender, project_id: project.id)
      {poll, _} = open_with!(project, 2, %{"sender_id" => sender.id})
      {:ok, 2} = Keila.Polls.Mailer.send_invitations(poll)
      [_, b | _] = ids(poll)

      assert {:ok, %{poll: fixed, event: event, informed: 2}} =
               Polls.fix_date(poll, b, [create_event: true, inform: true], :system)

      assert fixed.state == :closed
      assert to_string(fixed.chosen_option_id) == b
      assert fixed.event_id == event.id
      assert event.state == :draft

      kinds =
        from(n in Keila.Polls.Notification,
          where: n.poll_id == ^poll.id and n.kind != :invitation,
          select: n.kind
        )
        |> Keila.Repo.all()

      assert kinds == [:date_fixed, :date_fixed]
    end

    test "only closes the poll when nothing else is asked for", %{project: project} do
      {poll, _} = open_with!(project, 1)
      [a | _] = ids(poll)

      assert {:ok, %{event: nil, informed: 0, poll: fixed}} = Polls.fix_date(poll, a, [], :system)
      assert fixed.state == :closed
      assert is_nil(fixed.event_id)
    end

    test "a different date moves the draft event", %{project: project} do
      {poll, _} = open_with!(project, 1)
      [a, b | _] = ids(poll)

      {:ok, %{event: event}} = Polls.fix_date(poll, a, [create_event: true], :system)
      closed = Polls.get_poll(poll.id)
      assert Polls.changes_date?(closed, b)

      for choice <- [b, nil] do
        assert {:error, :event_exists} = Polls.close_poll(poll, choice)
        assert to_string(Polls.get_poll(poll.id).chosen_option_id) == a
      end

      refute Polls.changes_date?(closed, a)

      assert {:ok, %{moved_event: true, event: nil}} = Polls.fix_date(closed, b, [], :system)
      option = Enum.find(closed.options, &(to_string(&1.id) == b))
      moved = Keila.Events.get_event(event.id)
      assert moved.starts_at == option.starts_at
      assert moved.ends_at == option.ends_at
    end

    test "after the event invitation the date is changed on the event", %{project: project} do
      {poll, _} = open_with!(project, 1)
      [a, b | _] = ids(poll)

      {:ok, %{event: event}} = Polls.fix_date(poll, a, [create_event: true], :system)

      event
      |> Ecto.Changeset.change(
        invitations_sent_at: DateTime.truncate(DateTime.utc_now(), :second)
      )
      |> Keila.Repo.update!()

      closed = Polls.get_poll(poll.id)
      assert Polls.invited_event(closed).id == event.id
      assert {:error, :event_invited} = Polls.fix_date(closed, b, [inform: false], :system)
      assert to_string(Polls.get_poll(poll.id).chosen_option_id) == a
      assert {:ok, %{moved_event: false}} = Polls.fix_date(closed, a, [], :system)
    end

    test "nothing is changed when a later step fails", %{project: project} do
      {poll, _} = open_with!(project, 1)
      [a | _] = ids(poll)

      # The event cannot be created from a poll without a title.
      from(p in Poll, where: p.id == ^poll.id) |> Keila.Repo.update_all(set: [title: ""])

      assert {:error, %Ecto.Changeset{}} =
               Polls.fix_date(poll, a, [create_event: true], :system)

      unchanged = Polls.get_poll(poll.id)
      assert unchanged.state == :open
      assert is_nil(unchanged.chosen_option_id)
      assert Keila.Events.get_project_events(project.id, period: :all) == []
    end

    test "an outdated copy of the poll does not create a second event", %{project: project} do
      {poll, _} = open_with!(project, 1)
      [a | _] = ids(poll)

      assert {:ok, %{event: %{}}} = Polls.fix_date(poll, a, [create_event: true], :system)
      assert {:ok, %{event: nil}} = Polls.fix_date(poll, a, [create_event: true], :system)

      closed = Polls.get_poll(poll.id) |> Map.put(:event_id, nil)
      assert {:error, :event_exists} = Polls.create_event(closed, :system)

      assert [_] = Keila.Events.get_project_events(project.id, period: :all)
    end

    test "needs a known date and a sender to inform", %{project: project} do
      {poll, _} = open_with!(project, 1)
      [a | _] = ids(poll)

      assert {:error, :unknown_option} = Polls.fix_date(poll, "", [], :system)
      assert {:error, :no_sender} = Polls.fix_date(poll, a, [inform: true], :system)
      assert Polls.get_poll(poll.id).state == :open
    end
  end

  describe "creating a poll on one page" do
    test "a new poll takes the settings of the last poll", %{project: project} do
      sender = insert!(:mailings_sender, project_id: project.id)
      now = ~U[2026-12-10 10:20:30Z]

      fresh = Polls.new_poll(project.id, now)
      assert fresh.time_zone == "Europe/Luxembourg"
      assert is_nil(fresh.sender_id)
      assert fresh.closes_at == ~U[2026-12-17 10:00:00Z]

      poll!(project, %{
        "sender_id" => sender.id,
        "language" => "fr",
        "time_zone" => "Europe/Paris"
      })

      defaults = Polls.new_poll(project.id, now)
      assert defaults.sender_id == sender.id
      assert defaults.language == "fr"
      assert defaults.time_zone == "Europe/Paris"
      assert defaults.options == []
    end

    test "without polls the settings come from the last event", %{project: project} do
      sender = insert!(:mailings_sender, project_id: project.id)

      {:ok, _event} =
        Keila.Events.create_event(project.id, %{
          "title" => "Meeting",
          "starts_at" => DateTime.utc_now() |> DateTime.add(86_400, :second),
          "time_zone" => "Europe/Paris",
          "sender_id" => sender.id,
          "language" => "de"
        })

      defaults = Polls.new_poll(project.id)
      assert defaults.time_zone == "Europe/Paris"
      assert defaults.sender_id == sender.id
      assert defaults.language == "de"
    end

    test "the poll is created with the contacts of the chosen segments", %{project: project} do
      insert_n!(:contact, 3, fn _ -> [project_id: project.id] end)

      {:ok, segment} =
        Keila.Contacts.create_segment(project.id, %{"name" => "All", "filter" => %{}})

      params = %{
        "title" => "Board meeting",
        "options" => [%{"starts_at" => at(10, 18)}]
      }

      assert {:ok, poll} = Polls.create_poll_with_invitees(project.id, params, [segment.id])
      assert length(Polls.get_poll_participants(poll)) == 3

      assert {:ok, other} = Polls.create_poll_with_invitees(project.id, params, [""])
      assert Polls.get_poll_participants(other) == []

      assert {:error, %Ecto.Changeset{}} =
               Polls.create_poll_with_invitees(project.id, %{"title" => ""}, [segment.id])
    end
  end

  describe "use as new poll" do
    test "copies texts, settings and invitees without dates and answers", %{project: project} do
      sender = insert!(:mailings_sender, project_id: project.id)

      {poll, [p | _] = participants} =
        open_with!(project, 3, %{
          "description" => "Please answer soon.",
          "location" => "Club house",
          "sender_id" => sender.id,
          "language" => "fr",
          "show_names" => true,
          "allow_remarks" => true
        })

      [a | _] = ids(poll)
      {:ok, _} = Polls.answer(p, %{a => "yes"})
      {:ok, poll} = Polls.close_poll(poll, a)

      now = ~U[2026-12-10 10:20:30Z]
      assert {:ok, copy} = Polls.copy_poll(poll, now)
      copy = Polls.get_poll(copy.id)

      assert copy.id != poll.id
      assert copy.state == :draft
      assert copy.title == poll.title
      assert copy.description == "Please answer soon."
      assert copy.location == "Club house"
      assert copy.sender_id == sender.id
      assert copy.language == "fr"
      assert copy.show_names
      assert copy.allow_remarks
      assert copy.options == []
      assert is_nil(copy.chosen_option_id)
      assert is_nil(copy.event_id)
      assert copy.closes_at == ~U[2026-12-17 10:00:00Z]

      copied = Polls.get_poll_participants(copy)

      assert Enum.sort(Enum.map(copied, & &1.contact_id)) ==
               Enum.sort(Enum.map(participants, & &1.contact_id))

      assert Enum.all?(copied, &(Polls.answers_of(&1) == %{}))
    end
  end

  describe "poll list" do
    test "drafts come first, then the newest polls", %{project: project} do
      {open, _} = open_with!(project, 1, %{"title" => "Open"})
      draft = poll!(project, %{"title" => "Draft"})
      {newer_open, _} = open_with!(project, 1, %{"title" => "Newer open"})

      assert Enum.map(Polls.list_project_polls(project.id), & &1.id) ==
               [draft.id, newer_open.id, open.id]
    end

    test "best options so far per poll", %{project: project} do
      {poll, [p1, p2]} = open_with!(project, 2)
      [a, b, c] = ids(poll)
      empty = poll!(project)

      {:ok, _} = Polls.answer(p1, %{a => "yes", b => "yes", c => "no"})
      {:ok, _} = Polls.answer(p2, %{a => "maybe", b => "yes", c => "no"})

      best = Polls.best_options([poll, empty])
      assert best[poll.id] == [b]
      assert best[empty.id] == []
    end
  end
end
