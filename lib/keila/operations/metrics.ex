defmodule Keila.Operations.Metrics do
  @moduledoc """
  Numbers of the instance for monitoring (ADR 0036). Only counts and sizes,
  never names of people, addresses or texts.

  Sent and failed emails are counted from the stored emails. Deleting a campaign
  for good removes its emails, so these numbers then become smaller.
  """

  alias Keila.Operations.{Cache, Status}
  alias Keila.Repo

  @cache Keila.Operations.MetricsCache
  @query_options [timeout: 3000]
  @contact_states %{0 => "active", 1 => "unsubscribed", 2 => "unreachable"}

  @doc """
  The numbers, at most thirty seconds old, or `:error` when it takes too long.
  With `by_project: true` also per project.
  """
  def get(opts \\ []) do
    by_project = Keyword.get(opts, :by_project, false)
    Cache.fetch(@cache, {:metrics, by_project}, 30_000, 3000, fn -> read(by_project) end)
  end

  defp read(by_project) do
    metrics = %{
      projects: count("projects"),
      users: count("users"),
      contacts: contacts(),
      campaigns: campaigns(),
      segments: count("contacts_segments"),
      delivery: delivery(),
      queues: Status.queues(),
      storage: %{database_bytes: database_bytes(), file_bytes: file_bytes()}
    }

    if by_project, do: Map.put(metrics, :by_project, projects()), else: metrics
  end

  defp query(sql, params \\ []), do: Repo.query!(sql, params, @query_options).rows

  defp count(table) do
    [[count]] = query("SELECT count(*) FROM #{table}")
    count
  end

  defp contacts() do
    counts =
      for [status, count] <- query("SELECT status, count(*) FROM contacts GROUP BY status"),
          into: %{},
          do: {contact_state(status), count}

    empty = @contact_states |> Map.values() |> Map.new(&{&1, 0})
    by_state = Map.merge(empty, counts)
    %{total: by_state |> Map.values() |> Enum.sum(), by_status: by_state}
  end

  defp contact_state(status) when is_integer(status),
    do: Map.get(@contact_states, status, "other")

  defp contact_state(status), do: to_string(status)

  defp campaigns() do
    [[drafts, scheduled, sent]] =
      query("""
      SELECT count(*) FILTER (WHERE sent_at IS NULL AND scheduled_for IS NULL),
             count(*) FILTER (WHERE sent_at IS NULL AND scheduled_for IS NOT NULL),
             count(*) FILTER (WHERE sent_at IS NOT NULL)
      FROM mailings_campaigns
      """)

    %{draft: drafts, scheduled: scheduled, sent: sent}
  end

  defp delivery() do
    %{sent: spans("sent_at"), failed: spans("failed_at")}
  end

  defp spans(column) do
    [[hour, day, month]] =
      query("""
      SELECT count(*) FILTER (WHERE #{column} > now() at time zone 'utc' - interval '1 hour'),
             count(*) FILTER (WHERE #{column} > now() at time zone 'utc' - interval '24 hours'),
             count(*)
      FROM messages
      WHERE #{column} > now() at time zone 'utc' - interval '30 days'
      """)

    %{last_hour: hour, last_24_hours: day, last_30_days: month}
  end

  defp database_bytes() do
    [[bytes]] = query("SELECT pg_database_size(current_database())")
    bytes
  end

  defp file_bytes() do
    [[bytes]] = query("SELECT coalesce(sum(size), 0)::bigint FROM files")
    bytes
  end

  defp projects() do
    rows =
      query("""
      SELECT p.id, p.name,
        (SELECT count(*) FROM contacts c WHERE c.project_id = p.id),
        (SELECT count(*) FROM mailings_campaigns m WHERE m.project_id = p.id),
        (SELECT count(*) FROM messages s
          WHERE s.project_id = p.id
            AND s.sent_at > now() at time zone 'utc' - interval '30 days'),
        (SELECT coalesce(sum(f.size), 0)::bigint FROM files f WHERE f.project_id = p.id)
      FROM projects p
      ORDER BY p.id
      """)

    for [id, name, contacts, campaigns, sent, bytes] <- rows do
      {:ok, public_id} = Keila.Projects.Project.Id.cast(id)

      %{
        id: public_id,
        name: name,
        contacts: contacts,
        campaigns: campaigns,
        sent_last_30_days: sent,
        file_bytes: bytes
      }
    end
  end
end
