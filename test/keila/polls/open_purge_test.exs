defmodule Keila.Polls.OpenPurgeTest do
  use Keila.DataCase, async: false
  import ExUnit.CaptureLog
  import Keila.OpenPollsTestHelper

  alias Keila.Polls
  alias Keila.Polls.{Open, OpenPurgeWorker, OpenResponse, OpenVote}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    open_polls_ready!(project)
    %{project: project}
  end

  defp after_end(poll, days, seconds \\ 0),
    do: poll |> Open.ended_at() |> DateTime.add(days * 86_400 + seconds, :second)

  defp stored(poll),
    do: Repo.aggregate(from(r in OpenResponse, where: r.poll_id == ^poll.id), :count)

  test "deletes on the day, not a second before", %{project: project} do
    poll = open_poll!(project)
    response = respond!(poll)

    before = after_end(poll, 30, -1)
    :ok = Open.purge(before)
    assert [_] = Open.list_responses(poll, before)

    # Hidden at once, also when the job has not run
    due = after_end(poll, 30)
    assert Open.list_responses(poll, due) == []
    refute Open.get_response(poll, response.id, due)
    assert stored(poll) == 1

    :ok = Open.purge(due)
    assert stored(poll) == 0
    assert Repo.aggregate(OpenVote, :count) == 0
    assert Open.settings(poll).purged_at == due
    assert Polls.get_poll(poll.id)
  end

  test "counts from the time the poll was closed, if that is earlier", %{project: project} do
    poll = open_poll!(project, %{}, %{"retention_days" => 0})
    respond!(poll)
    {:ok, closed} = Polls.close_poll(poll)

    assert Open.list_responses(poll, closed.closed_at) == []
    :ok = Open.purge(DateTime.add(closed.closed_at, -1, :second))
    assert stored(poll) == 1
    :ok = Open.purge(closed.closed_at)
    assert stored(poll) == 0
  end

  test "keeps the number of answers from five on", %{project: project} do
    four = open_poll!(project)
    five = open_poll!(project)
    for _ <- 1..4, do: respond!(four)
    for _ <- 1..5, do: respond!(five)

    :ok = Open.purge(after_end(five, 30))
    assert is_nil(Open.settings(four).final_count)
    assert Open.settings(five).final_count == 5

    # A later run changes nothing
    :ok = Open.purge(after_end(five, 31))
    assert Open.settings(five).final_count == 5
    assert Open.settings(five).purged_at == after_end(five, 30)
  end

  test "leaves drafts and polls with invited people alone", %{project: project} do
    draft = date_poll!(project, %{"closes_at" => in_days(1)})
    {:ok, _} = Open.make_open(draft)

    invited = date_poll!(project, %{"closes_at" => in_days(5)})
    {:ok, 1} = Polls.add_participants(invited, [insert!(:contact, project_id: project.id).id])
    {:ok, _} = Polls.open_poll(invited)
    [participant] = Polls.get_poll_participants(invited)
    {:ok, _} = Polls.answer_all(participant, %{})

    :ok = Open.purge(in_days(400))
    assert is_nil(Open.settings(draft).purged_at)
    assert [%{answered_at: %DateTime{}}] = Polls.get_poll_participants(invited)
    assert map_size(Polls.answers_of(participant)) == 3
  end

  test "a poll that fails does not hold up the others", %{project: project} do
    broken = open_poll!(project)
    good = open_poll!(project)
    respond!(broken, "Broken")
    respond!(good, "Good")

    Repo.query!("""
    CREATE FUNCTION refuse_broken() RETURNS trigger AS $$
    BEGIN
      IF OLD.name = 'Broken' THEN RAISE EXCEPTION 'refused %', OLD.name; END IF;
      RETURN OLD;
    END $$ LANGUAGE plpgsql
    """)

    Repo.query!("""
    CREATE TRIGGER refuse_broken BEFORE DELETE ON poll_open_responses
    FOR EACH ROW EXECUTE FUNCTION refuse_broken()
    """)

    log = capture_log(fn -> Open.purge(after_end(good, 30)) end)
    assert log =~ "could not be deleted"
    refute log =~ "Broken"
    assert stored(broken) == 1
    assert is_nil(Open.settings(broken).purged_at)
    assert stored(good) == 0

    # The next run catches up
    Repo.query!("DROP TRIGGER refuse_broken ON poll_open_responses")
    :ok = Open.purge(after_end(good, 30))
    assert stored(broken) == 0
  end

  test "the job reports what stays overdue, and the status shows it", %{project: project} do
    poll = open_poll!(project)
    respond!(poll)
    poll = set_end!(poll, DateTime.add(DateTime.utc_now(:second), -32 * 86_400, :second))

    Keila.Operations.Cache.clear(Keila.Operations.StatusCache)
    assert {:ok, %{open_polls: %{deletion_overdue: 1}}} = Keila.Operations.Status.get()

    Repo.query!("""
    CREATE FUNCTION refuse_all() RETURNS trigger AS
    $$ BEGIN RAISE EXCEPTION 'refused'; END $$ LANGUAGE plpgsql
    """)

    Repo.query!("""
    CREATE TRIGGER refuse_all BEFORE DELETE ON poll_open_responses
    FOR EACH ROW EXECUTE FUNCTION refuse_all()
    """)

    assert capture_log(fn -> :ok = perform() end) =~ "1 open polls are past their deletion date"

    Repo.query!("DROP TRIGGER refuse_all ON poll_open_responses")
    refute capture_log(fn -> :ok = perform() end) =~ "past their deletion date"
    assert stored(poll) == 0
    Keila.Operations.Cache.clear(Keila.Operations.StatusCache)
  end

  test "the job is in the timetable" do
    config = Config.Reader.read!("config/config.exs", env: :prod, target: :host)
    {Oban.Cron, cron} = List.keyfind(config[:keila][Oban][:plugins], Oban.Cron, 0)
    assert {"37 * * * *", OpenPurgeWorker} in cron[:crontab]
  end

  defp perform, do: OpenPurgeWorker.perform(%Oban.Job{})
end
