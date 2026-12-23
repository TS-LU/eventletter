defmodule Keila.ReleaseTasksTest do
  @moduledoc "Release tasks that an operator runs after restoring a backup."
  # Changes the configuration of the whole instance
  use Keila.DataCase, async: false
  import ExUnit.CaptureIO
  import ExUnit.CaptureLog
  import Keila.OpenPollsTestHelper

  alias Keila.{Polls, ReleaseTasks}
  alias Keila.Polls.OpenResponse

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    open_polls_ready!(project)
    %{project: project}
  end

  defp stored(poll),
    do: Repo.all(from(r in OpenResponse, where: r.poll_id == ^poll.id, select: r.id))

  test "purges answers past their time", %{project: project} do
    poll = open_poll!(project)
    respond!(poll)

    assert capture_io(fn -> ReleaseTasks.purge_open_polls() end) =~ "nothing past its time"
    assert [_] = stored(poll)

    set_end!(poll, DateTime.add(DateTime.utc_now(:second), -40 * 86_400, :second))
    assert capture_io(fn -> ReleaseTasks.purge_open_polls() end) =~ "nothing past its time"
    assert stored(poll) == []
  end

  test "fails when something past its time could not be deleted", %{project: project} do
    poll = open_poll!(project)
    respond!(poll)
    set_end!(poll, DateTime.add(DateTime.utc_now(:second), -40 * 86_400, :second))

    Repo.query!("""
    CREATE FUNCTION refuse_delete() RETURNS trigger LANGUAGE plpgsql
    AS 'BEGIN RAISE EXCEPTION ''refused''; END'
    """)

    Repo.query!("""
    CREATE TRIGGER refuse_delete BEFORE DELETE ON poll_open_responses
    FOR EACH ROW EXECUTE FUNCTION refuse_delete()
    """)

    log =
      capture_log(fn ->
        assert_raise RuntimeError, ~r/past their time: 1\./, fn ->
          ReleaseTasks.purge_open_polls()
        end
      end)

    assert log =~ "could not be deleted"
    assert [_] = stored(poll)
  end

  test "deletes the answers that the log names", %{project: project} do
    poll = open_poll!(project)
    first = respond!(poll, "A. B.")
    second = respond!(poll, "C. D.")
    id = to_string(first.id)

    output = capture_io(fn -> ReleaseTasks.delete_open_answers(poll.id, [id]) end)
    assert output =~ "#{id}: deleted"
    assert stored(poll) == [second.id]

    output = capture_io(fn -> ReleaseTasks.delete_open_answers(poll.id, [id]) end)
    assert output =~ "#{id}: not stored"

    assert capture_io(fn -> ReleaseTasks.delete_open_answers(poll.id, :all) end) =~
             "1 answers deleted"

    assert stored(poll) == []
    assert Polls.get_poll(poll.id)
  end

  test "stops at an unknown poll" do
    assert_raise ArgumentError, "No poll npll_unknown", fn ->
      ReleaseTasks.delete_open_answers("npll_unknown", :all)
    end
  end
end
