defmodule Keila.DossierStats do
  @moduledoc """
  Statistics of the items of a dossier (ADR 0023): clicks per link and the
  first seven days of campaigns, reply and attendance rates of events,
  participation in date polls, and a comparison of dossiers. Only sums and
  rates; nothing is shown about single people.
  """

  import Ecto.Query

  alias Keila.CampaignGroups
  alias Keila.CampaignStats
  alias Keila.Events.Event
  alias Keila.Events.Participant
  alias Keila.Mailings.Message
  alias Keila.Polls
  alias Keila.Repo
  alias Keila.Tracking.Link

  @days 7
  @link_limit 20
  @replied [:accepted, :declined, :maybe, :waitlisted]
  @not_invited [:planned, :cancelled_by_organiser]

  @doc """
  Open and click rates after each of the first seven days following the
  sending, over the campaigns of the rows that track opens and clicks. The
  numbers add up from day to day. Returns an empty list without sent emails.
  """
  @spec first_week([CampaignStats.row()]) :: [
          %{day: pos_integer(), opened: float(), clicked: float()}
        ]
  def first_week(rows) do
    {ids, sent} = tracked(rows)

    if sent == 0 or
         Repo.exists?(
           from(t in Keila.Tracking.CampaignTotal,
             where: t.campaign_id in ^ids and (t.opened > 0 or t.clicked > 0)
           )
         ) do
      []
    else
      opened = per_day(ids, :opened_at)
      clicked = per_day(ids, :clicked_at)

      for day <- 1..@days do
        %{day: day, opened: up_to(opened, day, sent), clicked: up_to(clicked, day, sent)}
      end
    end
  end

  defp per_day(ids, field) do
    from(m in Message,
      where: m.campaign_id in ^ids and not is_nil(m.sent_at) and not is_nil(field(m, ^field)),
      select: %{
        day:
          fragment(
            "greatest(floor(extract(epoch from (? - ?)) / 86400), 0)::int",
            field(m, ^field),
            m.sent_at
          )
      }
    )
    |> subquery()
    |> group_by([d], d.day)
    |> select([d], {d.day, count()})
    |> Repo.all()
  end

  defp up_to(per_day, day, sent) do
    count = for {index, count} <- per_day, index < day, reduce: 0, do: (sum -> sum + count)
    rate(count, sent)
  end

  @doc """
  The most clicked links of the tracked campaigns of the rows, with the number
  of clicks, of emails in which the link was clicked and their share of the
  sent emails. Targets filled in per recipient are counted together and have
  no address (`Keila.Tracking.PublicLinks`).
  """
  @spec links([CampaignStats.row()]) :: [
          %{
            url: String.t() | nil,
            clicks: pos_integer(),
            emails: pos_integer() | nil,
            rate: float() | nil
          }
        ]
  def links(rows) do
    {tracked_ids, sent} = tracked(rows)
    ids = Enum.map(rows, & &1.campaign.id)
    static = Keila.Tracking.PublicLinks.static(ids)

    clicks =
      from(l in Link,
        join: c in assoc(l, :clicks),
        where: l.campaign_id in ^tracked_ids,
        select: %{
          url: fragment("CASE WHEN ? THEN ? END", l.url in ^static, l.url),
          message_id: c.message_id,
          n: fragment("1::bigint")
        }
      )

    daily =
      from(l in Link,
        join: k in Keila.Tracking.LinkCount,
        on: k.link_id == l.id,
        where: l.campaign_id in ^ids,
        select: %{
          url: fragment("CASE WHEN ? THEN ? END", l.url in ^static, l.url),
          message_id: fragment("NULL::bigint"),
          n: k.count
        }
      )

    combined = union_all(clicks, ^daily)

    from(c in subquery(combined),
      group_by: c.url,
      order_by: [desc: sum(c.n), asc: c.url],
      limit: @link_limit,
      select: %{
        url: c.url,
        clicks: type(sum(c.n), :integer),
        emails:
          fragment(
            "CASE WHEN count(*) = count(?) THEN count(DISTINCT ?) END",
            c.message_id,
            c.message_id
          )
      }
    )
    |> Repo.all()
    |> Enum.map(fn link ->
      Map.put(link, :rate, link.emails && rate(link.emails, sent))
    end)
  end

  defp tracked(rows) do
    rows = Enum.filter(rows, & &1.tracked?)
    {Enum.map(rows, & &1.campaign.id), rows |> Enum.map(& &1.sent) |> Enum.sum()}
  end

  @doc """
  One entry per event with sent invitations: invited people, replies and
  recorded attendance. The reply rate is nil for events without replies, the
  attendance rate as long as no attendance is recorded.
  """
  @spec events([Event.t()]) :: [map()]
  def events(events) do
    events = Enum.filter(events, & &1.invitations_sent_at)
    ids = Enum.map(events, & &1.id)

    counts =
      from(p in Participant,
        where: p.event_id in ^ids and not is_nil(p.contact_id),
        group_by: [p.event_id, p.state, p.attendance],
        select: {p.event_id, p.state, p.attendance, count()}
      )
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0))

    Enum.map(events, &event_entry(&1, Map.get(counts, &1.id, [])))
  end

  defp event_entry(event, counts) do
    # With opt-out, invited people are planned until they decline.
    not_invited =
      if event.reply_mode == :opt_out, do: @not_invited -- [:planned], else: @not_invited

    invited = sum(counts, fn {_, state, _, _} -> state not in not_invited end)

    replied =
      if event.reply_mode == :info,
        do: 0,
        else: sum(counts, fn {_, state, _, _} -> state in @replied end)

    recorded = sum(counts, fn {_, _, attendance, _} -> not is_nil(attendance) end)
    present = sum(counts, fn {_, _, attendance, _} -> attendance == :present end)

    %{
      event: event,
      invited: invited,
      replied: replied,
      reply_rate: if(event.reply_mode != :info, do: rate(replied, invited)),
      present: present,
      recorded: recorded,
      attendance_rate: rate(present, recorded)
    }
  end

  defp sum(counts, filter),
    do: counts |> Enum.filter(filter) |> Enum.map(&elem(&1, 3)) |> Enum.sum()

  @doc """
  One entry per date poll with invited people: how many answered. An open date
  poll has only the number of answers, because nobody was invited; it has no
  rate and does not count in the comparison of dossiers.
  """
  @spec polls([Polls.Poll.t()]) :: [map()]
  def polls(polls) do
    ids = Enum.map(polls, & &1.id)

    counts =
      from(p in Polls.Participant,
        where: p.poll_id in ^ids and not is_nil(p.contact_id) and not is_nil(p.invited_at),
        group_by: p.poll_id,
        select: {p.poll_id, count(p.id), count(p.answered_at)}
      )
      |> Repo.all()
      |> Map.new(fn {id, total, answered} -> {id, %{total: total, answered: answered}} end)

    # Those whose people and answers were deleted (`Keila.Polls.Retention`)
    final =
      for %{final_counts: %{"invited" => invited} = final} = poll when invited > 0 <- polls,
          into: %{},
          do: {poll.id, %{total: invited, answered: final["invited_answered"]}}

    counts = Map.merge(counts, final)
    open = polls |> Enum.reject(&(&1.state == :draft)) |> Polls.Open.answer_counts()

    Enum.flat_map(polls, fn poll ->
      case {Map.fetch(open, poll.id), counts[poll.id]} do
        {{:ok, answered}, _} ->
          [%{poll: poll, invited: nil, answered: answered, rate: nil}]

        {:error, %{total: total, answered: answered}} ->
          [%{poll: poll, invited: total, answered: answered, rate: rate(answered, total)}]

        {:error, nil} ->
          []
      end
    end)
  end

  @doc "The main rates of each group, for a comparison of dossiers."
  @spec comparison([CampaignGroups.Group.t()]) :: [map()]
  def comparison(groups) do
    Enum.map(groups, fn group ->
      rows = group |> CampaignGroups.list_campaigns() |> CampaignStats.rows()
      summary = CampaignStats.summary(rows)
      events = group |> CampaignGroups.list_events() |> events()
      polls = group |> CampaignGroups.list_polls() |> polls() |> Enum.filter(& &1.invited)
      replying = Enum.reject(events, &is_nil(&1.reply_rate))

      %{
        group: group,
        sent: summary.sums.sent,
        opened: summary.rates.opened,
        clicked: summary.rates.clicked,
        replied: rate(total(replying, :replied), total(replying, :invited)),
        attended: rate(total(events, :present), total(events, :recorded)),
        answered: rate(total(polls, :answered), total(polls, :invited))
      }
    end)
  end

  defp total(entries, key), do: entries |> Enum.map(&Map.fetch!(&1, key)) |> Enum.sum()

  defp rate(_part, 0), do: nil
  defp rate(part, total), do: Float.round(part * 100 / total, 1)
end
