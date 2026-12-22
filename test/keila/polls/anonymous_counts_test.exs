defmodule Keila.PollsAnonymousCountsTest do
  @moduledoc """
  An anonymous poll is counted only once it is closed and at least three people
  have answered: counts that move while answers come in, next to the list of who
  has answered, tell what a person answered.
  """
  use Keila.DataCase, async: true

  alias Keila.Exports.Reports
  alias Keila.Polls

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  defp at(days) do
    DateTime.utc_now()
    |> DateTime.add(days * 86_400, :second)
    |> DateTime.truncate(:second)
  end

  defp open_with!(project, n, attrs \\ %{}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Next board meeting",
            "time_zone" => "Europe/Luxembourg",
            "anonymous" => true,
            "options" => [%{"starts_at" => at(10)}, %{"starts_at" => at(11)}]
          },
          attrs
        )
      )

    contacts = insert_n!(:contact, n, fn _ -> [project_id: project.id] end)
    {:ok, ^n} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    {poll, Polls.get_poll_participants(poll)}
  end

  defp ids(poll), do: Enum.map(poll.options, &to_string(&1.id))

  defp answer_all!(poll, participants) do
    [a, b] = ids(poll)
    Enum.each(participants, &({:ok, _} = Polls.answer(&1, %{a => "yes", b => "no"})))
  end

  defp total_rows(poll),
    do: poll |> Polls.results_table() |> Enum.take(-3) |> Enum.map(&Enum.drop(&1, 7))

  defp assert_hidden(poll) do
    refute Polls.counts_shown?(poll)
    assert Polls.totals(poll) == %{}
    assert Polls.best_options([poll]) == %{poll.id => []}
    assert total_rows(poll) == [[nil, nil], [nil, nil], [nil, nil]]
    assert [{_, people}, {_, [_header | rows]}] = Reports.poll(poll)
    assert Enum.all?(rows, &match?([_date, "–", "–", "–"], &1))
    assert [_label, note] = List.last(people)
    assert note =~ "3"
  end

  defp assert_shown(poll, yes) do
    [a, _b] = ids(poll)

    assert Polls.counts_shown?(poll)
    assert Polls.totals(poll)[a] == %{yes: yes, maybe: 0, no: 0}
    assert Polls.best_options([poll]) == %{poll.id => [a]}
    assert total_rows(poll) == [[yes, 0], [0, 0], [0, yes]]
  end

  test "a running poll is not counted, however many have answered", %{project: project} do
    {poll, participants} = open_with!(project, 5)
    answer_all!(poll, participants)

    assert_hidden(Polls.get_poll(poll.id))
  end

  test "a passed deadline alone does not show the counts", %{project: project} do
    {poll, participants} = open_with!(project, 3)
    answer_all!(poll, participants)
    {:ok, poll} = poll |> Ecto.Changeset.change(closes_at: at(-1)) |> Keila.Repo.update()

    assert_hidden(Polls.get_poll(poll.id))
  end

  test "a closed poll is counted from three answers on", %{project: project} do
    {poll, participants} = open_with!(project, 3)
    answer_all!(poll, participants)
    {:ok, _} = Polls.close_poll(poll)

    assert_shown(Polls.get_poll(poll.id), 3)

    {:ok, poll} = Polls.archive_poll(Polls.get_poll(poll.id))
    assert_shown(Polls.get_poll(poll.id), 3)
  end

  test "a closed poll with two answers is never counted", %{project: project} do
    {poll, [p1, p2, p3]} = open_with!(project, 3)
    answer_all!(poll, [p1, p2])
    # An answer taken back does not count towards the three
    {:ok, _} = Polls.answer(p3, Map.new(ids(poll), &{&1, "yes"}))
    {:ok, _} = Polls.answer(p3, Map.new(ids(poll), &{&1, ""}))
    {:ok, _} = Polls.close_poll(poll)

    assert_hidden(Polls.get_poll(poll.id))
  end

  test "a closed poll cannot be opened again", %{project: project} do
    {poll, [first | _] = participants} = open_with!(project, 3)
    answer_all!(poll, participants)
    {:ok, closed} = Polls.close_poll(poll)
    [a, _b] = ids(poll)

    assert {:error, :poll_closed} = Polls.update_poll(closed, %{"closes_at" => at(5)})
    assert {:error, :poll_closed} = Polls.update_poll(poll, %{"closes_at" => at(5)})
    assert {:error, :invalid_state} = Polls.open_poll(closed)
    assert {:error, :poll_closed} = Polls.answer(first, %{a => "no"})
  end

  test "a poll with names is counted while it runs", %{project: project} do
    {poll, [p1, _]} = open_with!(project, 2, %{"anonymous" => false})
    answer_all!(poll, [p1])

    assert_shown(Polls.get_poll(poll.id), 1)
  end

  describe "a date added after answers came in" do
    test "is not counted while fewer than three have answered it", %{project: project} do
      {poll, [_, _, p3] = participants} = open_with!(project, 3)
      answer_all!(poll, participants)
      [a, b] = ids(poll)

      {:ok, _} =
        Polls.update_poll(poll, %{
          "options" =>
            Enum.map(poll.options, &%{"id" => &1.id, "starts_at" => &1.starts_at}) ++
              [%{"starts_at" => at(12)}]
        })

      poll = Polls.get_poll(poll.id)
      [_, _, added] = ids(poll)
      # Only one person answers again: their answer to the new date stays theirs
      {:ok, _} = Polls.answer(p3, %{a => "yes", b => "no", added => "no"})
      {:ok, _} = Polls.close_poll(poll)
      poll = Polls.get_poll(poll.id)

      assert Polls.counts_shown?(poll)
      assert Map.keys(Polls.totals(poll)) |> Enum.sort() == Enum.sort([a, b])
      assert Polls.counted_option_ids(poll) == MapSet.new([a, b])
      assert Polls.best_options([poll]) == %{poll.id => [a]}
      assert total_rows(poll) == [[3, 0, nil], [0, 0, nil], [0, 3, nil]]
      assert [{_, people}, {_, [_header, _, _, new_row]}] = Reports.poll(poll)
      assert [_date, "–", "–", "–"] = new_row
      assert ["–", note] = List.last(people)
      assert note =~ "3"
    end

    test "is counted once three have answered it", %{project: project} do
      {poll, participants} = open_with!(project, 3)
      answer_all!(poll, participants)

      {:ok, _} =
        Polls.update_poll(poll, %{
          "options" =>
            Enum.map(poll.options, &%{"id" => &1.id, "starts_at" => &1.starts_at}) ++
              [%{"starts_at" => at(12)}]
        })

      poll = Polls.get_poll(poll.id)
      [a, b, added] = ids(poll)

      Enum.each(participants, fn participant ->
        {:ok, _} = Polls.answer(participant, %{a => "yes", b => "no", added => "maybe"})
      end)

      {:ok, _} = Polls.close_poll(poll)

      assert Polls.totals(Polls.get_poll(poll.id))[added] == %{yes: 0, maybe: 3, no: 0}
    end
  end

  describe "choice" do
    defp choice!(project, n, attrs \\ %{}) do
      open_with!(
        project,
        n,
        Map.merge(
          %{
            "kind" => "choice",
            "max_choices" => 1,
            "options" => [%{"label" => "Red"}, %{"label" => "Blue"}]
          },
          attrs
        )
      )
    end

    defp with_option(poll, label) do
      %{
        "options" =>
          Enum.map(poll.options, &%{"id" => &1.id, "label" => &1.label}) ++ [%{"label" => label}]
      }
    end

    defp choose!(participant, option),
      do: {:ok, _} = Polls.answer_all(participant, %{to_string(option.id) => "yes"})

    test "takes no new option once someone has answered", %{project: project} do
      {poll, [p1 | _]} = choice!(project, 2)

      assert {:ok, poll} = Polls.update_poll(poll, with_option(poll, "Green"))
      poll = Polls.get_poll(poll.id)
      choose!(p1, hd(poll.options))

      assert {:error, changeset} = Polls.update_poll(poll, with_option(poll, "Yellow"))
      assert [options: {_, [validation: :anonymous_option]}] = changeset.errors
    end

    test "with names takes new options at any time", %{project: project} do
      {poll, [p1 | _]} = choice!(project, 2, %{"anonymous" => false})
      choose!(p1, hd(poll.options))

      assert {:ok, _} = Polls.update_poll(poll, with_option(poll, "Green"))
    end

    # As from an earlier version: the numbers of the other options and the
    # number of people would give away the one person's choice.
    test "with an option only one person saw shows no numbers at all", %{project: project} do
      {poll, [p1, p2, p3]} = choice!(project, 3)
      [red, blue] = poll.options
      choose!(p1, red)
      choose!(p2, blue)
      choose!(p3, red)

      green =
        Keila.Repo.insert!(%Keila.Polls.Option{poll_id: poll.id, label: "Green", position: 2})

      choose!(p3, green)

      running = Polls.get_poll(poll.id)
      refute Polls.counts_shown?(running)

      {:ok, _} = Polls.close_poll(running)
      closed = Polls.get_poll(poll.id)

      refute Polls.counts_shown?(closed)
      assert Polls.totals(closed) == %{}
      assert Polls.best_options([closed]) == %{poll.id => []}
      assert Enum.all?(total_rows(closed), &(&1 == [nil, nil, nil]))
    end
  end

  describe "limits" do
    @limited [%{"label" => "Red", "capacity" => 5}, %{"label" => "Blue"}]

    defp limited_params(project_anonymous) do
      %{
        "title" => "Workshops",
        "kind" => "choice",
        "time_zone" => "Europe/Luxembourg",
        "anonymous" => project_anonymous,
        "options" => @limited
      }
    end

    defp limits(poll, first, second) do
      [red, blue] = poll.options

      Polls.update_poll(Polls.get_poll(poll.id), %{
        "options" => [
          %{"id" => red.id, "label" => "Red", "capacity" => first},
          %{"id" => blue.id, "label" => "Blue", "capacity" => second}
        ]
      })
    end

    defp assert_limit_refused({:error, changeset}),
      do: assert([options: {_, [validation: :anonymous_limit]}] = changeset.errors)

    # A poll from an earlier version, which still took limits
    defp make_anonymous!(poll),
      do: poll |> Ecto.Changeset.change(anonymous: true) |> Keila.Repo.update!()

    test "an anonymous poll takes none", %{project: project} do
      assert_limit_refused(Polls.create_poll(project.id, limited_params(true)))

      {:ok, draft} = Polls.create_poll(project.id, limited_params(false))
      draft = Polls.get_poll(draft.id)
      assert_limit_refused(Polls.update_poll(draft, %{"anonymous" => true}))
    end

    test "a draft with a limit from before cannot be opened", %{project: project} do
      {:ok, draft} = Polls.create_poll(project.id, limited_params(false))
      draft = draft.id |> Polls.get_poll() |> make_anonymous!()

      assert {:error, :anonymous_limit} = Polls.open_poll(draft)
      assert {:ok, _} = limits(draft, nil, nil)
      assert {:ok, _} = Polls.open_poll(Polls.get_poll(draft.id))
    end

    test "a running poll keeps its limit, which can only be removed", %{project: project} do
      {poll, [p1 | _]} =
        open_with!(project, 2, %{"kind" => "choice", "anonymous" => false, "options" => @limited})

      poll = make_anonymous!(poll)
      [red, _blue] = poll.options
      {:ok, _} = Polls.answer_all(p1, %{to_string(red.id) => "yes"})

      assert {:ok, _} = limits(poll, 5, nil)

      for {first, second} <- [{9, nil}, {1, nil}, {5, 9}] do
        assert_limit_refused(limits(poll, first, second))
      end

      assert {:ok, _} = limits(poll, nil, nil)
    end

    test "a copy of an anonymous choice has none", %{project: project} do
      {:ok, poll} = Polls.create_poll(project.id, limited_params(false))
      poll = poll.id |> Polls.get_poll() |> make_anonymous!()

      assert {:ok, copy} = Polls.copy_poll(poll)
      assert Enum.map(Polls.get_poll(copy.id).options, & &1.capacity) == [nil, nil]
    end
  end
end
