defmodule Keila.Polls.AllowMaybeTest do
  use Keila.DataCase, async: true

  alias Keila.{Polls, Trash}
  alias Keila.Polls.Poll

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  defp open_poll!(project, attrs \\ %{}) do
    params =
      Map.merge(
        %{
          "title" => "Next board meeting",
          "options" => [
            %{"starts_at" => ~U[2099-03-02 18:00:00Z]},
            %{"starts_at" => ~U[2099-03-03 18:00:00Z]}
          ]
        },
        attrs
      )

    {:ok, poll} = Polls.create_poll(project.id, params)
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    {Polls.get_poll(poll.id), Polls.get_poll_participants(poll)}
  end

  defp ids(poll), do: Enum.map(poll.options, &to_string(&1.id))

  test "a poll offers it unless it is switched off", %{project: project} do
    {poll, [person, _]} = open_poll!(project)
    assert Poll.answers(poll) == [:yes, :maybe, :no]
    assert {:ok, _} = Polls.answer_all(person, %{hd(ids(poll)) => "maybe"})
  end

  test "without it nothing of an answer with it is saved", %{project: project} do
    {poll, [first, second]} = open_poll!(project, %{"allow_maybe" => "false"})
    assert Poll.answers(poll) == [:yes, :no]
    [a, b] = ids(poll)
    answers = %{a => "yes", b => "maybe"}

    assert {:error, :maybe_not_offered} = Polls.answer(first, answers)
    assert {:error, :maybe_not_offered} = Polls.answer_all(first, answers)
    assert {:error, :maybe_not_offered} = Polls.enter_answers(poll, first, answers)
    assert Polls.answers_of(first) == %{}
    refute Polls.answered?(poll)

    assert {:ok, _} = Polls.answer_all(second, %{a => "yes"})
    assert Polls.answers_of(second) == %{a => :yes, b => :no}
  end

  test "it is fixed in both directions after the first answer", %{project: project} do
    for {before, wanted} <- [{true, false}, {false, true}] do
      {poll, [person, _]} = open_poll!(project, %{"allow_maybe" => before})

      # Still free while the poll is open and nobody has answered
      {:ok, _} = Polls.update_poll(poll, %{"allow_maybe" => wanted})
      {:ok, poll} = Polls.update_poll(poll, %{"allow_maybe" => before})

      {:ok, _} = Polls.answer_all(person, %{hd(ids(poll)) => "yes"})

      assert {:error, %Ecto.Changeset{errors: [allow_maybe: _]}} =
               Polls.update_poll(poll, %{"allow_maybe" => wanted, "title" => "Other"})

      assert %{allow_maybe: ^before, title: "Next board meeting"} = Polls.get_poll(poll.id)

      assert {:ok, %{title: "Other"}} =
               Polls.update_poll(poll, %{"allow_maybe" => before, "title" => "Other"})
    end
  end

  test "answers left behind in an anonymous poll keep it fixed", %{project: project} do
    {poll, [person, _]} = open_poll!(project, %{"anonymous" => true})
    {:ok, person} = Polls.answer_all(person, %{hd(ids(poll)) => "maybe"})
    Keila.Repo.delete!(person)

    assert Polls.answered?(poll)
    assert {:error, %Ecto.Changeset{}} = Polls.update_poll(poll, %{"allow_maybe" => false})
  end

  test "the other kinds have no such setting", %{project: project} do
    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "kind" => "choice",
        "title" => "Which colour?",
        "allow_maybe" => "false",
        "options" => [%{"label" => "Red"}]
      })

    assert poll.allow_maybe
    assert {:ok, %{allow_maybe: true}} = Polls.update_poll(poll, %{"allow_maybe" => "false"})
  end

  test "a copy keeps the setting, a new poll offers it", %{project: project} do
    {poll, _} = open_poll!(project, %{"allow_maybe" => false})
    {:ok, copy} = Polls.copy_poll(poll)
    refute copy.allow_maybe
    assert Polls.new_poll(project.id).allow_maybe
  end

  test "the exports leave it out", %{project: project} do
    {poll, [person, _]} = open_poll!(project, %{"allow_maybe" => false})
    {:ok, _} = Polls.answer_all(person, %{hd(ids(poll)) => "yes"})

    csv = Polls.results_csv(poll)
    assert csv =~ "total_yes"
    assert csv =~ "total_no"
    refute csv =~ "total_maybe"

    [_, {_name, [header | rows]}] = Keila.Exports.Reports.poll(poll)
    assert header == ["Date", "Yes", "No"]
    assert [[_, 1, 0], [_, 0, 1]] = rows
  end

  test "a poll trashed before the update comes back with it", %{project: project} do
    {:ok, poll} = Polls.create_poll(project.id, %{"title" => "Old draft"})
    :ok = Polls.delete_poll(poll)
    [%{id: id}] = Trash.list(project.id).data
    entry = Keila.Repo.get!(Trash.Entry, id)

    tables =
      Enum.map(entry.snapshot["tables"], fn table ->
        Map.update!(table, "rows", fn rows -> Enum.map(rows, &Map.delete(&1, "allow_maybe")) end)
      end)

    entry |> Ecto.Changeset.change(snapshot: %{"tables" => tables}) |> Keila.Repo.update!()

    assert {:ok, _} = Trash.restore(project.id, entry.id)
    assert Polls.get_poll(poll.id).allow_maybe
  end
end
