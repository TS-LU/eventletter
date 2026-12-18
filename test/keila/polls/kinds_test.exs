defmodule Keila.Polls.KindsTest do
  use Keila.DataCase, async: false

  alias Keila.Polls

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{"name" => "Club"})
    contacts = for _ <- 1..3, do: insert!(:contact, project_id: project.id)

    %{project: project, contacts: contacts}
  end

  defp poll(project, contacts, params) do
    params = Map.merge(%{"title" => "Poll", "time_zone" => "Europe/Luxembourg"}, params)
    {:ok, poll} = Polls.create_poll(project.id, params)
    {:ok, _count} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)

    {poll, Enum.sort_by(Polls.get_poll_participants(poll), & &1.id)}
  end

  defp ids(poll), do: Enum.map(poll.options, &to_string(&1.id))
  defp choose(participant, ids), do: Polls.answer_all(participant, Map.new(ids, &{&1, "yes"}))

  test "a vote has yes, no and abstain, and takes one of them", context do
    %{project: project, contacts: contacts} = context
    {poll, [person | _]} = poll(project, contacts, %{"kind" => "vote"})

    assert Enum.map(poll.options, & &1.label) == ["yes", "no", "abstain"]
    [yes, no, _abstain] = ids(poll)

    assert choose(person, []) == {:error, :nothing_chosen}
    assert choose(person, [yes, no]) == {:error, :too_many_choices}
    assert {:ok, _} = choose(person, [no])
    assert Polls.answers_of(person) |> Map.fetch!(no) == :yes
    assert Polls.totals(poll)[yes].yes == 0
  end

  test "a choice keeps to the number of choices and to the places", context do
    %{project: project, contacts: contacts} = context

    {poll, [first, second, _third]} =
      poll(project, contacts, %{
        "kind" => "choice",
        "max_choices" => "2",
        "options" => [
          %{"label" => "Cake", "capacity" => "1"},
          %{"label" => "Coffee"},
          %{"label" => "Tea"}
        ]
      })

    [cake, coffee, tea] = ids(poll)

    assert choose(first, [cake, coffee, tea]) == {:error, :too_many_choices}
    assert {:ok, _} = choose(first, [cake])
    assert choose(second, [cake]) == {:error, :option_full}
    assert {:ok, _} = choose(second, [coffee])

    # Who has a place keeps it when saving again, and gives it up by leaving it out.
    assert {:ok, _} = choose(first, [cake, tea])
    assert Polls.taken_places(poll, second)[cake] == 1
    assert {:ok, _} = choose(first, [tea])
    assert {:ok, _} = choose(second, [cake])
  end

  test "an older choice form cannot leave more than the permitted choices", context do
    {poll, [person | _]} =
      poll(context.project, context.contacts, %{
        "kind" => "choice",
        "max_choices" => "1",
        "options" => [%{"label" => "A"}]
      })

    shown = Polls.shown_options(poll)
    [first] = ids(poll)

    {:ok, _} =
      Polls.update_poll(poll, %{
        "options" => [%{"id" => first, "label" => "A"}, %{"label" => "B"}]
      })

    [^first, second] = ids(Polls.get_poll(poll.id))
    assert {:ok, person} = choose(person, [second])
    assert {:error, :options_changed} = Polls.answer_all(person, %{first => "yes"}, shown: shown)
    assert Polls.answers_of(person) == %{first => :no, second => :yes}
  end

  test "people can leave a helper list again", context do
    %{project: project, contacts: contacts} = context

    {poll, [person | _]} =
      poll(project, contacts, %{
        "kind" => "helpers",
        "options" => [
          %{"label" => "Bar", "starts_at" => ~U[2099-05-01 12:00:00Z], "capacity" => 2}
        ]
      })

    [bar] = ids(poll)

    assert {:ok, _} = choose(person, [bar])
    assert {:ok, _} = choose(person, [])
    assert Polls.totals(poll)[bar].yes == 0
  end

  test "each kind asks for what its options need", %{project: project} do
    for {kind, option} <- [
          {"choice", %{"label" => ""}},
          {"helpers", %{"label" => "Bar"}},
          {"date", %{"label" => "no date"}}
        ] do
      params = %{"title" => "x", "kind" => kind, "options" => [option]}

      assert {:error, %Ecto.Changeset{}} = Polls.create_poll(project.id, params), kind
    end
  end

  test "only a date poll fixes a date or becomes an event", context do
    %{project: project, contacts: contacts} = context
    {poll, _} = poll(project, contacts, %{"kind" => "vote"})
    [yes | _] = ids(poll)

    assert Polls.fix_date(poll, yes, [], nil) == {:error, :not_a_date_poll}
    assert {:ok, closed} = Polls.close_poll(poll, yes)
    assert Polls.create_event(closed, nil) == {:error, :not_a_date_poll}
  end

  test "a copy of a choice keeps its options", context do
    %{project: project, contacts: contacts} = context

    {poll, _} =
      poll(project, contacts, %{
        "kind" => "choice",
        "results_hidden" => "true",
        "options" => [%{"label" => "Cake", "capacity" => "3"}]
      })

    assert {:ok, copy} = Polls.copy_poll(poll)
    copy = Polls.get_poll(copy.id)

    assert copy.kind == :choice
    assert copy.results_hidden
    assert [%{label: "Cake", capacity: 3}] = copy.options
  end

  test "does not let a limit go below the sign-ups", %{project: project} do
    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "kind" => "choice",
        "title" => "Bring something",
        "options" => [%{"label" => "Cake", "capacity" => "3"}]
      })

    contacts = for _ <- 1..2, do: insert!(:contact, project_id: project.id)
    {:ok, _} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    [option] = poll.options

    for participant <- Polls.get_poll_participants(poll),
        do: {:ok, _} = Polls.answer_all(participant, %{to_string(option.id) => "yes"})

    change = fn capacity ->
      Polls.update_poll(poll, %{
        "options" => [%{"id" => option.id, "label" => "Cake", "capacity" => capacity}]
      })
    end

    assert {:error, changeset} = change.("1")
    assert KeilaWeb.PollView.places_too_low?(%{changeset | action: :update})
    assert {:ok, _} = change.("2")
    assert {:ok, _} = change.("")
  end

  test "ignores a limit on a date", %{project: project} do
    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Dates",
        "options" => [%{"starts_at" => ~U[2099-05-01 12:00:00Z], "capacity" => "3"}]
      })

    assert [%{capacity: nil}] = poll.options
  end
end
