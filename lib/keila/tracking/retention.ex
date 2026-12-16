defmodule Keila.Tracking.Retention do
  @moduledoc """
  How long it is stored who opened or clicked (Eventletter).

  Opens and clicks of single persons stay for the retention period of their
  project (90 days unless chosen otherwise). After that the time on the message,
  the click and the entry in the history of the contact are removed. Only sums
  per campaign and per link remain, so the statistics of a campaign keep their
  numbers. This cannot be undone.

  Nothing is removed in the first 24 hours after the update that brought this,
  so that an operator can set a longer period first. The work is done in blocks,
  each in its own transaction, and a project that fails does not stop the others.
  """

  use Keila.Repo
  require Logger

  alias Keila.Mailings.Message
  alias Keila.Projects.Project
  alias Keila.Tracking.{CampaignTotal, Cleanup, Click, Event, LinkCount}

  @default_days 90
  @min_days 7
  @max_days 365
  @warn_above_days 180

  # The migration that added the retention period
  @migration 20_261_231_110_000
  @grace_hours 24
  @batch_size 5_000

  def default_days, do: @default_days
  def min_days, do: @min_days
  def max_days, do: @max_days
  def warn_above_days, do: @warn_above_days

  @doc "The retention period of a project in days."
  @spec days(Project.id()) :: pos_integer()
  def days(project_id),
    do: Keila.ProjectSettings.get_or_new(project_id).tracking_retention_days || @default_days

  @doc "The time before which nothing is removed."
  @spec starts_at() :: DateTime.t()
  def starts_at do
    from(s in "schema_migrations",
      where: s.version == @migration,
      select: type(s.inserted_at, :naive_datetime)
    )
    |> Repo.one!()
    |> DateTime.from_naive!("Etc/UTC")
    |> DateTime.add(@grace_hours, :hour)
  end

  @doc """
  Removes what is older than the retention period, in every project.

  `:batch_size` is the number of rows of one block.
  """
  @spec run(DateTime.t(), keyword()) :: :ok
  def run(now \\ DateTime.utc_now(), opts \\ []) do
    if DateTime.compare(now, starts_at()) != :lt do
      size = Keyword.get(opts, :batch_size, @batch_size)

      from(p in Project, select: p.id, order_by: p.id)
      |> Repo.all()
      |> Enum.each(&run_safely(&1, now, size))
    end

    :ok
  end

  @doc "The latest runs of a project that removed something."
  @spec list_cleanups(Project.id()) :: [%Cleanup{}]
  def list_cleanups(project_id) do
    from(c in Cleanup,
      where: c.project_id == ^project_id,
      order_by: [desc: c.inserted_at, desc: c.id],
      limit: 10
    )
    |> Repo.all()
  end

  defp run_safely(project_id, now, size) do
    run_project(project_id, now, size)
  rescue
    e ->
      Logger.error("Retention of project #{project_id} failed: #{Exception.message(e)}")
  end

  defp run_project(project_id, now, size) do
    before = now |> DateTime.add(-days(project_id), :day) |> DateTime.truncate(:second)
    at = DateTime.truncate(now, :second)

    reduce_messages(project_id, before, size, at, nil)
    in_blocks(fn -> reduce_clicks(project_id, before, size) end, size)
    in_blocks(fn -> delete_events(project_id, before, size) end, size)
  end

  # Repeats a block until it finds less than a full one.
  defp in_blocks(block, size) do
    {:ok, count} = Repo.transaction(block)
    if count == size, do: in_blocks(block, size), else: :ok
  end

  # Adds the old opens and clicks to the sums of their campaign, then removes the
  # times from the messages. The entry of the run grows with each block, so that
  # it is right also when a later block fails.
  defp reduce_messages(project_id, before, size, at, cleanup) do
    {:ok, {count, cleanup}} =
      Repo.transaction(fn ->
        # Locked, so that the sums and the removal see the same rows.
        ids =
          from(m in Message,
            where: m.project_id == ^project_id,
            where: m.opened_at < ^before or m.clicked_at < ^before,
            select: m.id,
            limit: ^size,
            lock: "FOR UPDATE"
          )
          |> Repo.all()

        {length(ids), note(cleanup, reduce_block(ids, before), project_id, at)}
      end)

    if count == size, do: reduce_messages(project_id, before, size, at, cleanup), else: :ok
  end

  defp reduce_block(ids, before) do
    block = from(m in Message, where: m.id in ^ids)

    sums =
      from(m in block,
        group_by: m.campaign_id,
        select: %{
          campaign_id: m.campaign_id,
          opened: filter(count(), m.opened_at < ^before),
          clicked: filter(count(), m.clicked_at < ^before)
        }
      )
      |> Repo.all()

    Enum.each(sums, &add_total/1)

    from(m in block, where: m.opened_at < ^before, update: [set: [opened_at: nil]])
    |> Repo.update_all([])

    from(m in block, where: m.clicked_at < ^before, update: [set: [clicked_at: nil]])
    |> Repo.update_all([])

    {sum(sums, :opened), sum(sums, :clicked)}
  end

  defp note(cleanup, {0, 0}, _project_id, _at), do: cleanup

  defp note(nil, {opens, clicks}, project_id, at) do
    Repo.insert!(%Cleanup{
      project_id: project_id,
      opens: opens,
      clicks: clicks,
      inserted_at: at
    })
  end

  defp note(cleanup, {opens, clicks}, _project_id, _at) do
    cleanup
    |> Ecto.Changeset.change(opens: cleanup.opens + opens, clicks: cleanup.clicks + clicks)
    |> Repo.update!()
  end

  defp sum(sums, key), do: sums |> Enum.map(&Map.fetch!(&1, key)) |> Enum.sum()

  # Mails that belong to no campaign have no statistics to keep.
  defp add_total(%{campaign_id: nil}), do: :ok

  defp add_total(%{opened: opened, clicked: clicked} = total) do
    Repo.insert_all(CampaignTotal, [total],
      on_conflict: from(t in CampaignTotal, update: [inc: [opened: ^opened, clicked: ^clicked]]),
      conflict_target: [:campaign_id]
    )
  end

  # The clicks on a link become a number per link and day. Only the rows of the
  # clicks are locked, not their links or campaigns, so that sending goes on.
  defp reduce_clicks(project_id, before, size) do
    links =
      from(l in Keila.Tracking.Link,
        join: k in Keila.Mailings.Campaign,
        on: k.id == l.campaign_id,
        where: k.project_id == ^project_id,
        select: l.id
      )

    ids =
      from(c in Click,
        where: c.link_id in subquery(links) and c.inserted_at < ^before,
        select: c.id,
        limit: ^size,
        lock: "FOR UPDATE"
      )
      |> Repo.all()

    from(c in Click,
      join: l in assoc(c, :link),
      where: c.id in ^ids,
      group_by: [c.link_id, l.campaign_id, fragment("?::date", c.inserted_at)],
      select: %{
        link_id: c.link_id,
        campaign_id: l.campaign_id,
        day: type(fragment("?::date", c.inserted_at), :date),
        count: count()
      }
    )
    |> Repo.all()
    |> Enum.each(fn %{count: n} = row ->
      Repo.insert_all(LinkCount, [row],
        on_conflict: from(k in LinkCount, update: [inc: [count: ^n]]),
        conflict_target: [:link_id, :day]
      )
    end)

    from(c in Click, where: c.id in ^ids) |> Repo.delete_all()
    length(ids)
  end

  # The history of a contact loses the old entries about opening and clicking.
  defp delete_events(project_id, before, size) do
    contacts =
      from(c in Keila.Contacts.Contact, where: c.project_id == ^project_id, select: c.id)

    ids =
      from(e in Event,
        where: e.contact_id in subquery(contacts),
        where: e.type in [:open, :click] and e.inserted_at < ^before,
        select: e.id,
        limit: ^size,
        lock: "FOR UPDATE"
      )
      |> Repo.all()

    from(e in Event, where: e.id in ^ids) |> Repo.delete_all()
    length(ids)
  end
end
