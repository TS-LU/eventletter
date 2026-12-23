defmodule Keila.Polls.ConcurrencyTest do
  # Runs with real database connections outside the test sandbox, so that
  # parallel requests really overlap. The data is removed afterwards.
  use ExUnit.Case, async: false
  import Ecto.Query
  import Keila.Factory
  import Keila.OpenPollsTestHelper
  alias Ecto.Adapters.SQL.Sandbox
  alias Keila.{Polls, Repo}
  alias Keila.Polls.Open

  @parallel 6

  setup do
    %{user: user, account: account, project: project, poll: poll} =
      unboxed(fn ->
        user = insert!(:user)
        account = insert!(:account, group: insert!(:group))
        Keila.Accounts.set_user_account(user.id, account.id)
        {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
        open_polls_ready!(project)
        contacts = insert_n!(:contact, 3, fn _ -> [project_id: project.id] end)

        {:ok, poll} =
          Polls.create_poll(project.id, %{
            "title" => "Next board meeting",
            "time_zone" => "Europe/Luxembourg",
            "options" => [
              %{"starts_at" => ~U[2099-03-02 18:00:00Z]},
              %{"starts_at" => ~U[2099-03-03 18:00:00Z]}
            ]
          })

        {:ok, 3} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
        {:ok, poll} = Polls.open_poll(poll)
        %{user: user, account: account, project: project, poll: Polls.get_poll(poll.id)}
      end)

    on_exit(fn ->
      unboxed(fn ->
        Keila.Projects.delete_project(project.id)
        Repo.delete_all(from(u in Keila.Auth.User, where: u.id == ^user.id))
        Repo.delete_all(from(a in Keila.Accounts.Account, where: a.id == ^account.id))
        Repo.delete_all(from(g in Keila.Auth.Group, where: g.id == ^account.group_id))
      end)
    end)

    %{project: project, poll: poll}
  end

  defp unboxed(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp in_parallel(funs) do
    funs
    |> Enum.map(fn fun -> Task.async(fn -> unboxed(fun) end) end)
    |> Task.await_many(30_000)
  end

  test "fixing the date in parallel creates exactly one event", %{project: project, poll: poll} do
    [option | _] = poll.options

    results =
      in_parallel(
        for _ <- 1..@parallel,
            do: fn -> Polls.fix_date(poll, option.id, [create_event: true], :system) end
      )

    assert Enum.all?(results, &match?({:ok, _}, &1))
    assert 1 == Enum.count(results, &match?({:ok, %{event: %{}}}, &1))

    unboxed(fn ->
      assert [event] = Keila.Events.get_project_events(project.id, period: :all)
      assert Polls.get_poll(poll.id).event_id == event.id
    end)
  end

  test "the last place of a shift goes to exactly one person", %{project: project} do
    {poll, participants} =
      unboxed(fn ->
        {:ok, poll} =
          Polls.create_poll(project.id, %{
            "kind" => "helpers",
            "title" => "Summer party",
            "time_zone" => "Europe/Luxembourg",
            "options" => [
              %{"label" => "Bar", "starts_at" => ~U[2099-03-02 18:00:00Z], "capacity" => "1"}
            ]
          })

        contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
        {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
        {:ok, poll} = Polls.open_poll(poll)
        {Polls.get_poll(poll.id), Polls.get_poll_participants(poll)}
      end)

    [option] = poll.options
    answer = %{to_string(option.id) => "yes"}

    results =
      in_parallel(
        for participant <- participants,
            do: fn -> Polls.answer_all(participant, answer) end
      )

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :option_full})) == 1
    assert unboxed(fn -> Polls.taken_places(poll) end) == %{to_string(option.id) => 1}
  end

  test "anonymous answers given at the same time are all kept", %{project: project} do
    {poll, participants} =
      unboxed(fn ->
        {:ok, poll} =
          Polls.create_poll(project.id, %{
            "title" => "Secret ballot",
            "time_zone" => "Europe/Luxembourg",
            "anonymous" => true,
            "options" => [
              %{"starts_at" => ~U[2099-03-02 18:00:00Z]},
              %{"starts_at" => ~U[2099-03-03 18:00:00Z]}
            ]
          })

        contacts = insert_n!(:contact, @parallel, fn _ -> [project_id: project.id] end)
        {:ok, @parallel} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
        {:ok, poll} = Polls.open_poll(poll)
        {Polls.get_poll(poll.id), Polls.get_poll_participants(poll)}
      end)

    [a, b] = Enum.map(poll.options, &to_string(&1.id))
    answer = %{a => "yes", b => "no"}

    # Each answer writes all votes anew: nothing may get lost or doubled
    for _round <- 1..3 do
      results =
        in_parallel(
          for participant <- participants,
              do: fn -> Polls.answer(participant, answer) end
        )

      assert Enum.all?(results, &match?({:ok, _}, &1))

      unboxed(fn ->
        votes = from(v in Keila.Polls.Vote, where: v.poll_id == ^poll.id)
        assert Repo.aggregate(votes, :count) == 2 * @parallel
        assert Enum.all?(participants, &(Polls.answers_of(&1) == %{a => :yes, b => :no}))
      end)
    end
  end

  test "no answer is saved after the poll was closed", %{poll: poll} do
    participants = unboxed(fn -> Polls.get_poll_participants(poll) end)
    [option | _] = poll.options
    answer = %{to_string(option.id) => "yes"}

    results =
      in_parallel(
        [fn -> Polls.close_poll(poll) end] ++
          for(participant <- participants, do: fn -> Polls.answer(participant, answer) end)
      )

    unboxed(fn ->
      closed = Polls.get_poll(poll.id)
      saved = Polls.answers_by_person(closed) |> Enum.count(fn {_p, a} -> a != %{} end)

      # Every answer either came before the poll was closed or was refused.
      assert saved == Enum.count(results, &match?({:ok, %Polls.Participant{}}, &1))

      late =
        from(v in Polls.Vote, where: v.poll_id == ^poll.id and v.inserted_at > ^closed.closed_at)
        |> Repo.aggregate(:count)

      assert late == 0
    end)
  end

  test "an answer and switching off \"maybe\" never both win", %{poll: poll} do
    [participant | _] = unboxed(fn -> Polls.get_poll_participants(poll) end)
    [option | _] = poll.options

    [answered, updated] =
      in_parallel([
        fn -> Polls.answer_all(participant, %{to_string(option.id) => "maybe"}) end,
        fn -> Polls.update_poll(poll, %{"allow_maybe" => false}) end
      ])

    case answered do
      {:ok, _} -> assert {:error, %Ecto.Changeset{}} = updated
      {:error, :maybe_not_offered} -> assert {:ok, %{allow_maybe: false}} = updated
    end
  end

  test "answers to an open poll stop at the maximum", %{project: project} do
    poll = unboxed(fn -> open_poll!(project, %{}, %{"max_responses" => 2}) end)

    results =
      in_parallel(for n <- 1..@parallel, do: fn -> Open.respond(poll, %{"name" => "P#{n}"}) end)

    assert Enum.count(results, &match?({:ok, _}, &1)) == 2
    assert Enum.count(results, &(&1 == {:error, :full})) == @parallel - 2
    assert unboxed(fn -> length(Open.list_responses(poll)) end) == 2
  end

  test "the same form sent several times at once is stored once", %{project: project} do
    poll = unboxed(fn -> open_poll!(project) end)
    key = Polls.OpenResponse.new_link_key()

    results =
      in_parallel(
        for _ <- 1..@parallel,
            do: fn -> Open.respond(poll, %{"name" => "A. B."}, link_key: key) end
      )

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :already_sent})) == @parallel - 1
  end

  test "no answer to an open poll is saved after it was closed", %{project: project} do
    poll = unboxed(fn -> open_poll!(project) end)
    answer = fn -> Open.respond(poll, %{"name" => "A. B."}) end
    results = in_parallel([answer, answer, fn -> Polls.close_poll(poll) end, answer, answer])
    saved = Enum.count(results, &match?({:ok, %Polls.OpenResponse{}}, &1))

    assert Enum.count(results, &(&1 == {:error, :poll_closed})) == 4 - saved
    assert unboxed(fn -> length(Open.list_responses(poll)) end) == saved
  end

  test "a poll becomes open or gets invited people, not both", %{project: project} do
    contact = unboxed(fn -> insert!(:contact, project_id: project.id) end)

    for _round <- 1..5 do
      poll = unboxed(fn -> date_poll!(project) end)

      in_parallel([
        fn -> Open.make_open(poll) end,
        fn -> Polls.add_participants(poll, [contact.id]) end
      ])

      unboxed(fn ->
        invited? = Polls.get_poll_participants(poll) != []
        assert invited? != not is_nil(Open.settings(poll))
      end)
    end
  end

  test "an address gets no more than three emails at once", %{project: project} do
    alias Keila.Polls.{OpenMailer, OpenNotification, OpenResponse, OpenSend}

    ids =
      unboxed(fn ->
        poll = open_poll!(project)
        attrs = %{"email" => "zoe@example.org", "wants_link" => "true"}
        responses = for _ <- 1..@parallel, do: respond!(poll, "A. B.", attrs).id
        Repo.all(from(n in OpenNotification, where: n.response_id in ^responses, select: n.id))
      end)

    results = in_parallel(for id <- ids, do: fn -> OpenMailer.deliver(id) end)
    assert Enum.all?(results, &(&1 == :ok))

    unboxed(fn ->
      written = from(n in OpenNotification, where: n.id in ^ids and not is_nil(n.message_id))
      assert Repo.aggregate(written, :count) == 3
      assert Repo.aggregate(from(r in OpenResponse, where: not is_nil(r.email)), :count) == 3
      Repo.delete_all(OpenSend)
      Repo.delete_all(from(j in Oban.Job, where: j.worker == "Keila.Polls.OpenMailWorker"))
    end)
  end

  test "a date that is fixed during the confirmation is told once", %{project: project} do
    alias Keila.Polls.OpenNotification

    {poll, response} =
      unboxed(fn ->
        poll = open_poll!(project)
        attrs = %{"email" => "zoe@example.org", "wants_date" => "true"}
        {poll, respond!(poll, "A. B.", attrs)}
      end)

    [option | _] = poll.options

    in_parallel([
      fn -> Open.confirm_email(poll, response.id) end,
      fn -> Polls.fix_date(poll, option.id, [], :system) end,
      fn -> Open.purge() end
    ])

    unboxed(fn ->
      query =
        from(n in OpenNotification, where: n.response_id == ^response.id and n.kind == :date)

      assert Repo.aggregate(query, :count) == 1
      Repo.delete_all(from(j in Oban.Job, where: j.worker == "Keila.Polls.OpenMailWorker"))
    end)
  end
end
