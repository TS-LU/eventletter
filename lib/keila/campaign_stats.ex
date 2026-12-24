defmodule Keila.CampaignStats do
  @moduledoc """
  Statistics over several campaigns (ADR 0016): sums and rates for a
  campaign group, a project or the whole instance.

  The numbers are counted from the messages of each campaign in the same way
  as Keila's statistics of a single campaign. Rates are based on the sent
  emails. Campaigns with "do not track" have no opens and clicks; they are
  left out of the open and click rates. Hard bounces and complaints are only
  recorded for senders that report them (Amazon SES); with SMTP they are not
  available.
  """

  import Ecto.Query

  alias Keila.Mailings.{Campaign, Message, Sender}
  alias Keila.Repo

  @counters [
    :recipients,
    :sent,
    :failed,
    :opened,
    :clicked,
    :unsubscribed,
    :hard_bounces,
    :complaints
  ]

  @bounce_sender_types ["ses"]

  @type row :: %{
          campaign: Campaign.t(),
          recipients: non_neg_integer(),
          sent: non_neg_integer(),
          failed: non_neg_integer(),
          opened: non_neg_integer(),
          clicked: non_neg_integer(),
          unsubscribed: non_neg_integer(),
          hard_bounces: non_neg_integer(),
          complaints: non_neg_integer(),
          tracked?: boolean()
        }

  @doc "Names of the counted numbers, in display order."
  @spec counters() :: [atom()]
  def counters, do: @counters

  @doc """
  Returns one row per sent campaign with its counts, newest first.
  Campaigns that were not sent are left out.
  """
  @spec rows([Campaign.t()]) :: [row()]
  def rows(campaigns) do
    campaigns = Enum.filter(campaigns, & &1.sent_at)
    counts = counts_by_campaign(Enum.map(campaigns, & &1.id))

    campaigns
    |> Enum.sort_by(& &1.sent_at, {:desc, DateTime})
    |> Enum.map(fn campaign ->
      counts = Map.get(counts, campaign.id, empty_counts())
      Map.merge(counts, %{campaign: campaign, tracked?: tracked?(campaign, counts)})
    end)
  end

  defp counts_by_campaign([]), do: %{}

  defp counts_by_campaign(ids) do
    from(m in Message,
      where: m.campaign_id in ^ids,
      group_by: m.campaign_id,
      select:
        {m.campaign_id,
         %{
           recipients: count(),
           sent: filter(count(), not is_nil(m.sent_at)),
           failed: filter(count(), not is_nil(m.failed_at)),
           opened: filter(count(), not is_nil(m.opened_at)),
           clicked: filter(count(), not is_nil(m.clicked_at)),
           unsubscribed: filter(count(), not is_nil(m.unsubscribed_at)),
           hard_bounces: filter(count(), not is_nil(m.hard_bounce_received_at)),
           complaints: filter(count(), not is_nil(m.complaint_received_at))
         }}
    )
    |> Repo.all()
    |> Map.new()
    |> add_totals(ids)
  end

  # Eventletter: opens and clicks past the retention period are only sums
  defp add_totals(counts, ids) do
    from(t in Keila.Tracking.CampaignTotal, where: t.campaign_id in ^ids)
    |> Repo.all()
    |> Enum.reduce(counts, fn total, counts ->
      Map.update(
        counts,
        total.campaign_id,
        %{empty_counts() | opened: total.opened, clicked: total.clicked},
        &%{&1 | opened: &1.opened + total.opened, clicked: &1.clicked + total.clicked}
      )
    end)
  end

  defp empty_counts, do: Map.new(@counters, &{&1, 0})

  # Eventletter: nothing is measured by default, so opens and clicks are only
  # shown for a campaign that has some (sent before measuring was switched off)
  defp tracked?(%Campaign{settings: %{do_not_track: true}}, _counts), do: false
  defp tracked?(_campaign, counts), do: counts.opened > 0 or counts.clicked > 0

  @doc """
  Adds up rows. Returns the sums, the rates in percent (or nil without sent
  emails) and whether bounces are recorded for any of the campaigns.
  """
  @spec summary([row()]) :: map()
  def summary(rows) do
    campaigns = Enum.map(rows, & &1.campaign)
    reporting = bounce_senders(campaigns)

    totals(rows)
    |> Map.put(:bounces_recorded?, Keila.Bounces.enabled?() or reporting != MapSet.new())
    # Only the sending service reports complaints, a mailbox does not.
    |> Map.put(:complaints_recorded?, reporting != MapSet.new())
  end

  defp totals(rows) do
    sums =
      Map.new(@counters, fn key -> {key, rows |> Enum.map(&Map.get(&1, key)) |> Enum.sum()} end)

    tracked = Enum.filter(rows, & &1.tracked?)
    tracked_sent = tracked |> Enum.map(& &1.sent) |> Enum.sum()

    %{
      campaigns: length(rows),
      untracked_campaigns: length(rows) - length(tracked),
      sums: sums,
      rates: %{
        opened: rate(tracked |> Enum.map(& &1.opened) |> Enum.sum(), tracked_sent),
        clicked: rate(tracked |> Enum.map(& &1.clicked) |> Enum.sum(), tracked_sent),
        unsubscribed: rate(sums.unsubscribed, sums.sent),
        failed: rate(sums.failed, sums.recipients),
        hard_bounces: rate(sums.hard_bounces, sums.sent),
        complaints: rate(sums.complaints, sums.sent)
      }
    }
  end

  @doc """
  Groups rows by the month in which the campaigns were sent, oldest first,
  with the open and click rates of each month.
  """
  @spec by_month([row()]) :: [%{month: Date.t(), campaigns: pos_integer(), rates: map()}]
  def by_month(rows) do
    rows
    |> Enum.group_by(fn row ->
      Date.beginning_of_month(DateTime.to_date(row.campaign.sent_at))
    end)
    |> Enum.sort_by(&elem(&1, 0), Date)
    |> Enum.map(fn {month, rows} ->
      summary = totals(rows)
      %{month: month, campaigns: length(rows), sent: summary.sums.sent, rates: summary.rates}
    end)
  end

  defp rate(_part, 0), do: nil
  defp rate(part, total), do: Float.round(part * 100 / total, 1)

  # The senders of the campaigns whose service reports bounces.
  defp bounce_senders(campaigns) do
    case campaigns |> Enum.map(& &1.sender_id) |> Enum.reject(&is_nil/1) |> Enum.uniq() do
      [] ->
        MapSet.new()

      sender_ids ->
        from(s in Sender, where: s.id in ^sender_ids)
        |> Repo.all()
        |> Enum.filter(&(&1.config && &1.config.type in @bounce_sender_types))
        |> MapSet.new(& &1.id)
    end
  end

  @periods ["30d", "12m", "all"]

  @doc "Periods for the overviews: last 30 days, last 12 months, everything."
  @spec periods() :: [String.t()]
  def periods, do: @periods

  @doc "Returns the period for a parameter; the default is the last 12 months."
  @spec period(term()) :: String.t()
  def period(value) when value in @periods, do: value
  def period(_value), do: "12m"

  @doc "Start of a period, or nil for everything."
  @spec since(String.t(), DateTime.t()) :: DateTime.t() | nil
  def since(period, now \\ DateTime.utc_now())
  def since("30d", now), do: DateTime.add(now, -30, :day)
  def since("12m", now), do: DateTime.add(now, -365, :day)
  def since(_period, _now), do: nil

  @doc "Returns the campaigns of a project sent since the given time."
  @spec project_campaigns(Keila.Projects.Project.id(), DateTime.t() | nil) :: [Campaign.t()]
  def project_campaigns(project_id, since) do
    from(c in Campaign, where: c.project_id == ^project_id and not is_nil(c.sent_at))
    |> where_since(since)
    |> Repo.all()
  end

  @doc """
  Numbers per project for the whole instance: campaigns sent since the given
  time, sent emails and rates. Only numbers, no people. Projects without a
  sent campaign in the period are left out.
  """
  @spec instance(DateTime.t() | nil) :: [map()]
  def instance(since) do
    campaigns =
      from(c in Campaign,
        where: not is_nil(c.sent_at),
        select: struct(c, [:id, :project_id, :sender_id, :sent_at, :settings])
      )
      |> where_since(since)
      |> Repo.all()

    rows = rows(campaigns)

    names =
      from(p in Keila.Projects.Project,
        where: p.id in ^Enum.uniq(Enum.map(campaigns, & &1.project_id)),
        select: {p.id, p.name}
      )
      |> Repo.all()
      |> Map.new()

    bouncing = bounce_senders(campaigns)

    rows
    |> Enum.group_by(& &1.campaign.project_id)
    |> Enum.map(fn {project_id, rows} ->
      reporting? = Enum.any?(rows, &(&1.campaign.sender_id in bouncing))

      summary =
        totals(rows)
        |> Map.put(:bounces_recorded?, Keila.Bounces.enabled?() or reporting?)
        |> Map.put(:complaints_recorded?, reporting?)

      %{project_id: project_id, name: Map.get(names, project_id), summary: summary}
    end)
    |> Enum.sort_by(&String.downcase(&1.name || ""))
  end

  defp where_since(query, nil), do: query
  defp where_since(query, since), do: where(query, [c], c.sent_at >= ^since)
end
