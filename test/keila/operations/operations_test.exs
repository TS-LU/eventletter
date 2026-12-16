defmodule Keila.OperationsTest do
  use Keila.DataCase, async: false

  alias Keila.Operations.{Cache, Health, Metrics, Status}

  setup do
    Cache.clear(Keila.Operations.HealthCache)
    Cache.clear(Keila.Operations.StatusCache)
    Cache.clear(Keila.Operations.MetricsCache)
    :ok
  end

  test "ready when the database answers and every migration ran" do
    assert %{pending: 0, applied: applied, expected: expected} = Health.migrations()
    assert applied >= expected
    assert Health.ready?()
  end

  test "a migration that has not run is counted" do
    [[latest]] = Repo.query!("SELECT max(version) FROM schema_migrations").rows |> Enum.to_list()
    Repo.query!("DELETE FROM schema_migrations WHERE version = $1", [latest])

    assert Health.migrations().pending == 1
    refute Health.ready?()
  end

  test "status has versions, queues, activity and backup" do
    {:ok, status} = Status.get()

    assert status.version == Keila.Instance.current_version()
    assert status.database.migrations.pending == 0
    assert status.queues["mailer"]["available"] == 0
    assert status.queues["mailer"]["oldest_age_seconds"] == nil
    assert status.activity == %{sending_now: false, running_campaigns: 0, executing_jobs: 0}
    assert status.backup.state == :not_configured
    assert status.update.newer_version == nil
  end

  test "a waiting job shows in its queue" do
    Oban.insert!(Keila.Instance.UpdateCronWorker.new(%{}))

    assert Status.queues()["system"]["available"] == 1
    assert Status.queues()["system"]["oldest_age_seconds"] >= 0
  end

  test "numbers of a known stock" do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{name: "Example Club"})

    insert!(:contact, project_id: project.id)
    insert!(:contact, project_id: project.id, status: :unsubscribed)

    now = DateTime.utc_now(:second)

    for {sent_at, failed_at} <- [
          {now, nil},
          {DateTime.add(now, -2, :day), nil},
          {DateTime.add(now, -40, :day), nil},
          {nil, now}
        ] do
      Repo.insert!(%Keila.Mailings.Message{
        project_id: project.id,
        status: if(sent_at, do: :sent, else: :failed),
        sent_at: sent_at,
        failed_at: failed_at
      })
    end

    {:ok, metrics} = Metrics.get(by_project: true)

    assert metrics.contacts.total == 2
    assert metrics.contacts.by_status == %{"active" => 1, "unsubscribed" => 1, "unreachable" => 0}
    assert metrics.delivery.sent == %{last_hour: 1, last_24_hours: 1, last_30_days: 2}
    assert metrics.delivery.failed == %{last_hour: 1, last_24_hours: 1, last_30_days: 1}
    assert metrics.storage.database_bytes > 0

    assert [%{id: id, name: "Example Club", contacts: 2, sent_last_30_days: 2}] =
             Enum.filter(metrics.by_project, &(&1.name == "Example Club"))

    assert id == project.id
  end

  test "a failed read can be remembered, so that it is not run again at once" do
    cache = Keila.Operations.HealthCache
    test = self()

    failing = fn ->
      send(test, :ran)
      Process.sleep(200)
    end

    assert Cache.fetch(cache, :down, 1000, 20, failing, on_error: false) == {:ok, false}
    assert Cache.fetch(cache, :down, 1000, 20, failing, on_error: false) == {:ok, false}
    assert_received :ran
    refute_received :ran
  end

  test "a slow read ends in an error and is not kept" do
    slow = fn -> Process.sleep(200) end

    assert Cache.fetch(Keila.Operations.StatusCache, :slow, 1000, 20, slow) == :error
    assert Cache.fetch(Keila.Operations.StatusCache, :slow, 1000, 100, fn -> 1 end) == {:ok, 1}
    assert Cache.fetch(Keila.Operations.StatusCache, :slow, 1000, 100, fn -> 2 end) == {:ok, 1}
  end
end
