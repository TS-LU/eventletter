defmodule Keila.Polls.OpenResultsTest do
  # Not async: open polls look at the whole instance for overdue answers.
  use Keila.DataCase, async: false
  use Oban.Testing, repo: Keila.Repo
  import Keila.OpenPollsTestHelper
  import Swoosh.TestAssertions

  alias Keila.{Archive, CampaignGroups, DossierStats, Events, Polls, ProjectExport}
  alias Keila.Exports.Reports
  alias Keila.Polls.{NoticeMark, Open, OrganizerNotice, OrganizerNoticeWorker}

  @name "Zenobia Quux"
  @email "zenobia.quux@example.org"

  setup do
    user = insert!(:activated_user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    open_polls_ready!(project)
    %{project: project, user: user}
  end

  defp ago(seconds), do: DateTime.add(DateTime.utc_now(:second), -seconds, :second)
  defp days_ago(days), do: ago(days * 86_400)

  defp named_response!(poll),
    do: respond!(poll, @name, %{"email" => @email, "wants_date" => "true"})

  defp ids(poll), do: Enum.map(poll.options, &to_string(&1.id))

  # An open poll with `count` answers that has ended two minutes ago.
  defp ended_poll!(project, count, settings \\ %{"show_totals" => "true"}) do
    poll = open_poll!(project, %{}, settings)
    for _ <- 1..count//1, do: respond!(poll)
    set_end!(poll, ago(120))
  end

  defp invited_poll!(project, attrs \\ %{}) do
    contacts = insert_n!(:contact, 3, fn _ -> [project_id: project.id] end)
    poll = date_poll!(project, attrs)
    {:ok, 3} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, _} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    [first | rest] = ids(poll)

    for participant <- Polls.get_poll_participants(poll) do
      answers = Map.new(rest, &{&1, "no"}) |> Map.put(first, "yes")
      {:ok, _} = Polls.answer_all(participant, answers)
    end

    poll
  end

  # An answer without the checks, for a poll that is closed.
  defp insert_response!(poll) do
    Repo.insert!(%Keila.Polls.OpenResponse{
      poll_id: poll.id,
      name: "A. B.",
      link_key: Keila.Polls.OpenResponse.new_link_key()
    })
  end

  defp refute_person(text) do
    refute text =~ ~r/zenobia|quux/i
    true
  end

  describe "counts for organisers" do
    test "come from the open answers, also while the poll runs", %{project: project} do
      poll = open_poll!(project)
      [first, second, third] = ids(poll)
      respond!(poll)
      respond!(poll, "C. D.", %{"answers" => %{first => "yes", second => "maybe"}})

      assert Polls.totals(poll) == %{
               first => %{yes: 2, maybe: 0, no: 0},
               second => %{yes: 0, maybe: 1, no: 1},
               third => %{yes: 0, maybe: 0, no: 2}
             }

      assert Polls.counts_shown?(poll)
      assert Polls.best_options([poll]) == %{poll.id => [first]}
      assert Polls.participant_counts([poll])[poll.id] == %{total: 0, invited: 0, answered: 2}

      assert %{reason: {:most_yes, 2, 0}, options: [%{id: id}]} =
               Polls.Recommendation.explain(poll, Polls.totals(poll))

      assert to_string(id) == first
    end

    test "do not mix polls", %{project: project} do
      open = open_poll!(project)
      other = open_poll!(project)
      invited = invited_poll!(project)
      respond!(open)

      counts = Polls.participant_counts([open, other, invited])
      assert counts[open.id].answered == 1
      assert counts[other.id].answered == 0
      assert counts[invited.id] == %{total: 3, invited: 0, answered: 3}

      assert Polls.best_options([open, other, invited]) == %{
               open.id => [hd(ids(open))],
               other.id => [],
               invited.id => [hd(ids(invited))]
             }
    end

    test "stop at the deletion date, also when the job is late", %{project: project} do
      poll = open_poll!(project)
      for _ <- 1..5, do: respond!(poll)

      poll = set_end!(poll, DateTime.add(days_ago(30), 60, :second))
      assert map_size(Polls.totals(poll)) == 3
      assert Polls.participant_counts([poll])[poll.id].answered == 5

      poll = set_end!(poll, days_ago(30))
      assert Polls.totals(poll) == %{}
      refute Polls.counts_shown?(poll)
      assert Polls.best_options([poll]) == %{poll.id => []}
      assert is_nil(Polls.participant_counts([poll])[poll.id].answered)
      assert KeilaWeb.PollView.hidden_result_note(poll) == "The answers have been deleted."

      # The job keeps the number from five answers on.
      Open.purge()
      assert Polls.participant_counts([poll])[poll.id].answered == 5
      assert Polls.totals(poll) == %{}
    end

    test "polls with invited people keep their counts", %{project: project} do
      poll = invited_poll!(project)
      assert Polls.totals(poll)[hd(ids(poll))] == %{yes: 3, maybe: 0, no: 0}
      assert Polls.counts_shown?(poll)
      assert Open.answers_kept([poll]) == %{}
      assert Open.answer_counts([poll]) == %{}
      assert Open.public_totals(poll) == %{}
    end

    test "anonymous polls keep hiding theirs until they are closed", %{project: project} do
      poll = invited_poll!(project, %{"anonymous" => true})
      assert Polls.totals(poll) == %{}
      refute Polls.counts_shown?(poll)

      {:ok, poll} = Polls.close_poll(poll)
      assert Polls.totals(poll)[hd(ids(poll))] == %{yes: 3, maybe: 0, no: 0}
    end
  end

  describe "public_totals/1" do
    test "only after the end and from five answers on", %{project: project} do
      poll = open_poll!(project, %{}, %{"show_totals" => "true"})
      for _ <- 1..4, do: respond!(poll)
      assert Open.public_totals(set_end!(poll, ago(120))) == %{}

      poll = set_end!(poll, in_days(5))
      respond!(poll)
      assert Open.public_totals(poll) == %{}

      poll = set_end!(poll, ago(120))
      [first, second, third] = ids(poll)
      none = %{yes: 0, maybe: 0, no: 5}

      assert Open.public_totals(poll) == %{
               first => %{yes: 5, maybe: 0, no: 0},
               second => none,
               third => none
             }
    end

    test "after closing early, also with a poll read before", %{project: project} do
      poll = open_poll!(project, %{}, %{"show_totals" => "true"})
      for _ <- 1..5, do: respond!(poll)
      {:ok, _} = Polls.close_poll(poll)
      # Answers and deletions that began before the end may still be on their way.
      assert Open.public_totals(poll) == %{}
      later = DateTime.add(DateTime.utc_now(), 59, :second)
      assert Open.public_totals(poll, DateTime.add(later, -5, :second)) == %{}
      assert map_size(Open.public_totals(poll, DateTime.add(later, 2, :second))) == 3
    end

    test "only when the organiser shows them", %{project: project} do
      assert Open.public_totals(ended_poll!(project, 5, %{})) == %{}
    end

    test "not for a date added late that few have answered", %{project: project} do
      poll = open_poll!(project, %{}, %{"show_totals" => "true"})
      for _ <- 1..5, do: respond!(poll)

      options =
        Enum.map(poll.options, &%{"id" => &1.id, "starts_at" => &1.starts_at}) ++
          [%{"starts_at" => in_days(13)}]

      {:ok, _} = Polls.update_poll(poll, %{"options" => options}, %{sensitive_answer: :no})
      poll = Polls.get_poll(poll.id)
      for _ <- 1..4, do: respond!(poll)

      totals = poll |> set_end!(ago(120)) |> Open.public_totals()
      late = List.last(ids(poll))
      assert totals |> Map.keys() |> Enum.sort() == Enum.sort(ids(poll) -- [late])
      assert Enum.all?(totals, fn {_id, t} -> t.yes + t.maybe + t.no == 9 end)
    end

    test "gone once an answer was deleted after the end", %{project: project} do
      poll = open_poll!(project, %{}, %{"show_totals" => "true"})
      [first | _] = for _ <- 1..7, do: respond!(poll)

      # Before the end a deletion changes nothing that others have seen.
      :ok = Open.delete_response(poll, first.id)
      poll = set_end!(poll, ago(120))
      assert Open.public_totals(poll)[hd(ids(poll))].yes == 6

      [next | _] = Open.list_responses(poll)
      :ok = Open.delete_response(poll, next.id)
      assert Open.public_totals(poll) == %{}
      # Organisers see the answers that are left.
      assert Polls.totals(poll)[hd(ids(poll))].yes == 5
    end

    test "a deletion that waited past the end hides them, too", %{project: project} do
      poll = ended_poll!(project, 6)
      [first | _] = Open.list_responses(poll)
      :ok = Open.delete_response(poll, first.id, ago(180))
      assert Open.public_totals(poll) == %{}
    end

    test "gone from the deletion date on", %{project: project} do
      poll = ended_poll!(project, 5)
      assert map_size(Open.public_totals(poll)) == 3
      assert poll |> set_end!(days_ago(30)) |> Open.public_totals() == %{}
    end
  end

  describe "exports name nobody who answered an open poll" do
    setup %{project: project} do
      poll = open_poll!(project)
      named_response!(poll)
      respond!(poll)
      {:ok, _} = Polls.close_poll(poll, hd(poll.options).id)
      %{poll: Polls.get_poll(poll.id)}
    end

    test "the ZIP file of the project has no results and says so", %{project: project, poll: poll} do
      invited = invited_poll!(project)
      {:ok, {_name, binary}} = ProjectExport.build(project)
      {:ok, files} = :zip.extract(binary, [:memory])
      files = Map.new(files, fn {name, content} -> {List.to_string(name), content} end)

      refute Map.has_key?(files, "polls/results-#{poll.id}.csv")
      assert Map.has_key?(files, "polls/results-#{invited.id}.csv")
      assert files["polls.csv"] =~ to_string(poll.id)
      assert files["README.txt"] =~ "everybody with the link can answer are not in this"
      files |> Map.values() |> Enum.join() |> refute_person()
    end

    test "without open polls the note is left out", %{poll: poll, project: project} do
      Repo.delete!(poll)
      {:ok, {_name, binary}} = ProjectExport.build(project)
      {:ok, files} = :zip.extract(binary, [:memory])
      {_, readme} = List.keyfind(files, ~c"README.txt", 0)
      refute readme =~ "everybody with the link"
    end

    test "the report has the number and the chosen date, none per date", %{poll: poll} do
      [chosen | _] = Polls.option_labels(poll)

      assert [{"Poll", [["Answered", "fewer than 5"], ["Fixed date", ^chosen]]}] =
               Reports.poll(poll)

      # The small number is not given exactly, since the file stays.
      for _ <- 1..3, do: insert_response!(poll)
      assert [{"Poll", [["Answered", 5] | _]}] = Reports.poll(poll)
    end

    test "the report says when the answers are deleted", %{poll: poll} do
      poll = set_end!(poll, days_ago(30))
      Open.purge()

      assert [{"Poll", [["Answered", "–"], ["Fixed date", _], ["–", note]]}] = Reports.poll(poll)
      assert note == "The answers have been deleted."
    end

    test "the archive and the dossier", %{project: project, poll: poll} do
      invited = invited_poll!(project)
      draft = date_poll!(project, %{"title" => "Draft only"})
      {:ok, _} = Open.make_open(draft)
      {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Season"})
      {:ok, 3} = CampaignGroups.set_polls(group, [poll.id, invited.id, draft.id])

      document = Archive.Documents.build(:poll, poll, project: project)
      assert document.files == []
      headings = Enum.map(document.sections, & &1.heading)
      assert headings == ["Poll", "Result"]

      assert [%{type: "pairs", rows: [["Answered", "fewer than 5"] | _]}] =
               List.last(document.sections).blocks

      dossier = Archive.Documents.build(:dossier, group, project: project)

      for document <- [document, dossier] do
        document |> inspect(limit: :infinity, printable_limit: :infinity) |> refute_person()
      end

      # Nobody was invited, so there is no rate, and the rates of others stay.
      assert {"Polls", [_header, row]} = group |> Reports.dossier() |> List.keyfind("Polls", 0)
      assert row == [poll.title, nil, "fewer than 5", nil]

      assert [%{invited: nil, answered: 2, rate: nil}] =
               group |> CampaignGroups.list_polls() |> DossierStats.polls()

      assert [%{answered: nil}] = DossierStats.comparison([group])
    end

    test "an event from the poll has no participants", %{poll: poll, user: user} do
      insert!(:contact, project_id: poll.project_id, email: @email)
      {:ok, event} = Polls.create_event(poll, {:user, user.id})
      assert event.starts_at == hd(poll.options).starts_at
      assert Events.get_event_participants(event) == []
      event |> inspect(limit: :infinity) |> refute_person()
    end
  end

  describe "the email to organisers" do
    defp deliver_all do
      for job <- all_enqueued(worker: OrganizerNoticeWorker),
          do: perform_job(OrganizerNoticeWorker, job.args)
    end

    test "gives the title and the number of answers", %{project: project} do
      poll = open_poll!(project, %{"notify_organizers" => true})
      response = named_response!(poll)
      respond!(poll)

      assert OrganizerNotice.run() == 1
      deliver_all()

      assert_email_sent(fn mail ->
        assert mail.subject == "New answers: Next hike"
        assert mail.text_body =~ "There are new answers in “Next hike”."
        assert mail.text_body =~ "2 people have answered so far."
        refute_person(mail.subject <> mail.text_body <> mail.html_body)
      end)

      # Without news no further email; a change is news.
      later = DateTime.add(DateTime.utc_now(), 3601, :second)
      assert OrganizerNotice.run(later) == 0
      {:ok, _} = Open.change_response(response, %{"name" => @name, "answers" => %{}})
      assert OrganizerNotice.run(later) == 1
    end

    test "is off unless the poll asks for it", %{project: project} do
      project |> open_poll!() |> respond!()
      refute Repo.exists?(NoticeMark)
      assert OrganizerNotice.run() == 0
    end

    test "does not go out when all answers were deleted meanwhile", %{
      project: project,
      user: user
    } do
      poll = open_poll!(project, %{"notify_organizers" => true})
      respond!(poll)
      assert OrganizerNotice.deliver(poll.id, user.id, 0) == :ok
      assert OrganizerNotice.deliver(set_end!(poll, days_ago(31)).id, user.id, 0) == :skipped

      set_end!(poll, in_days(5))
      {:ok, 1} = Open.delete_all_responses(poll)
      assert OrganizerNotice.deliver(poll.id, user.id, 0) == :skipped
    end
  end
end
