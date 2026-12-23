defmodule Keila.Operations.Status do
  @moduledoc """
  The state of the instance for monitoring (ADR 0036). Numbers and states only,
  nothing about people or contents.
  """

  alias Keila.{Backups, Instance, Repo}
  alias Keila.Operations.{Cache, Health}

  @cache Keila.Operations.StatusCache
  @queues ["mailer", "system_mailer", "campaign_renderer", "campaign_scheduler", "system"]
  @states ["available", "executing", "scheduled", "retryable"]
  @query_options [timeout: 2000]

  @doc "The state, at most ten seconds old, or `:error` when it takes too long."
  def get(), do: Cache.fetch(@cache, :status, 10_000, 2000, &read/0)

  defp read() do
    queues = queues()
    {uptime_ms, _} = :erlang.statistics(:wall_clock)
    now = DateTime.utc_now(:second)

    %{
      version: Instance.current_version(),
      revision: revision(),
      started_at: DateTime.add(now, -div(uptime_ms, 1000)),
      uptime_seconds: div(uptime_ms, 1000),
      database: %{ok: true, migrations: Health.migrations()},
      queues: queues,
      sending: Keila.Operations.Sending.view(),
      maintenance: Keila.Operations.Maintenance.view(),
      activity: activity(queues),
      backup: backup(now),
      polls: %{deletion_overdue: Keila.Polls.Retention.overdue_count(now, @query_options)},
      open_polls: %{deletion_overdue: Keila.Polls.Open.overdue_count(now, @query_options)},
      update: update()
    }
  end

  defp revision() do
    case System.get_env("EVENTLETTER_REVISION") do
      value when value in [nil, ""] -> nil
      value -> value
    end
  end

  @doc "Jobs per queue and state, and how long the oldest one has been waiting."
  def queues() do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT queue, state::text, count(*),
               extract(epoch FROM (now() at time zone 'utc') - min(scheduled_at))::bigint
        FROM oban_jobs
        WHERE state::text = ANY($1)
        GROUP BY queue, state
        """,
        [@states],
        @query_options
      )

    empty = Map.new(@states, &{&1, 0}) |> Map.put("oldest_age_seconds", nil)

    Enum.reduce(rows, Map.new(@queues, &{&1, empty}), fn [queue, state, count, age], queues ->
      Map.update(queues, queue, Map.put(empty, state, count), fn entry ->
        entry = Map.put(entry, state, count)

        if state == "available",
          do: %{entry | "oldest_age_seconds" => max(age, 0)},
          else: entry
      end)
    end)
  end

  # Whether something is being sent, for example before an update or a backup.
  defp activity(queues) do
    %{rows: [[campaigns, sending]]} =
      Repo.query!(
        """
        SELECT
          (SELECT count(DISTINCT campaign_id) FROM messages WHERE status IN (0, 1, 2)),
          EXISTS (SELECT 1 FROM messages WHERE status = 2)
          OR EXISTS (SELECT 1 FROM messages
                     WHERE status = 1 AND (retry_at IS NULL OR retry_at <= (now() AT TIME ZONE 'UTC')))
        """,
        [],
        @query_options
      )

    %{
      sending_now: sending,
      running_campaigns: campaigns,
      executing_jobs: queues |> Map.values() |> Enum.map(& &1["executing"]) |> Enum.sum()
    }
  end

  defp backup(now) do
    status = Backups.status(now)
    at = status.finished_at

    %{
      state: status.state,
      last_success_at: if(status.state in [:ok, :stale], do: at),
      age_hours: at && div(DateTime.diff(now, at), 3600),
      stale: status.state == :stale
    }
  end

  defp update() do
    newest =
      Instance.get_available_updates()
      |> Enum.map(& &1.version)
      |> Enum.max_by(&Version.parse!/1, Version, fn -> nil end)

    %{check_enabled: Instance.update_checks_enabled?(), newer_version: newest}
  end
end
