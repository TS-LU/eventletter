defmodule Keila.Mailings.CampaignAudience do
  @moduledoc """
  Who a campaign goes to, for the campaign list: the name of its segment and
  the number of recipients. For sent campaigns this is the number of messages
  that were created; otherwise it is the number of active contacts the
  segment selects now, with the same filter as the delivery.
  """
  import Ecto.Query

  alias Keila.Contacts
  alias Keila.Contacts.Contact
  alias Keila.Mailings.{Campaign, Message}
  alias Keila.Repo

  @type t :: %{segment_name: String.t() | nil, count: non_neg_integer()}

  @spec get(Campaign.t()) :: t()
  def get(%Campaign{id: id} = campaign), do: get_all([campaign])[id]

  @doc """
  The audiences of the campaigns of one project, by campaign. Segments and
  messages are read once, and each segment is counted once.
  """
  @spec get_all([Campaign.t()]) :: %{Campaign.id() => t()}
  def get_all([]), do: %{}

  def get_all([%Campaign{project_id: project_id} | _] = campaigns) do
    segments = project_id |> Contacts.get_project_segments() |> Map.new(&{&1.id, &1})
    {sent, unsent} = Enum.split_with(campaigns, &match?(%DateTime{}, &1.sent_at))
    sent_counts = message_counts(Enum.map(sent, & &1.id))

    active_counts =
      unsent
      |> Enum.map(& &1.segment_id)
      |> Enum.uniq()
      |> Map.new(&{&1, active_count(project_id, segments[&1])})

    Map.new(campaigns, fn campaign ->
      segment = segments[campaign.segment_id]

      count =
        if campaign.sent_at,
          do: Map.get(sent_counts, campaign.id, 0),
          else: active_counts[campaign.segment_id]

      {campaign.id, %{segment_name: segment && segment.name, count: count}}
    end)
  end

  @type breakdown :: %{
          count: non_neg_integer(),
          digest: String.t(),
          unsubscribed: non_neg_integer(),
          unreachable: non_neg_integer(),
          registrants: non_neg_integer()
        }

  @doc """
  Who a campaign to `segment` (`nil` for all contacts) would go to now, and who
  of the group is left out. Each contact is counted once: by its status, or as
  one that the delivery leaves out because it only registered for an event
  (ADR 0031). `digest` changes whenever another set of contacts would receive
  the campaign, also when their number stays the same.
  """
  @spec breakdown(Keila.Projects.Project.id(), Contacts.Segment.t() | nil) :: breakdown()
  def breakdown(project_id, segment) do
    audience = Keila.Events.Registrations.audience_filter(segment)
    {count, digest} = count_and_digest(project_id, with_status(audience, "active"))
    unsubscribed = count(project_id, with_status(audience, "unsubscribed"))
    unreachable = count(project_id, with_status(audience, "unreachable"))
    in_group = count(project_id, (segment && segment.filter) || %{})

    %{
      count: count,
      digest: digest,
      unsubscribed: unsubscribed,
      unreachable: unreachable,
      # The delivery selects a part of the group, so the difference is exact
      registrants: max(in_group - count - unsubscribed - unreachable, 0)
    }
  end

  defp with_status(filter, status), do: %{"$and" => [filter, %{"status" => status}]}

  defp count(project_id, filter),
    do: Contacts.get_project_contacts_count(project_id, filter: filter)

  defp count_and_digest(project_id, filter) do
    from(c in Contact,
      where: c.project_id == ^project_id,
      select:
        {count(c.id),
         fragment("md5(coalesce(string_agg(?::text, ',' ORDER BY ?), ''))", c.id, c.id)}
    )
    |> Contacts.Query.apply(filter: filter, sort: false)
    |> Repo.one()
  end

  defp message_counts([]), do: %{}

  defp message_counts(ids) do
    from(m in Message,
      where: m.campaign_id in ^ids,
      group_by: m.campaign_id,
      select: {m.campaign_id, count()}
    )
    |> Repo.all()
    |> Map.new()
  end

  defp active_count(project_id, segment) do
    segment_filter = Keila.Events.Registrations.audience_filter(segment)
    filter = %{"$and" => [segment_filter, %{"status" => "active"}]}
    Contacts.get_project_contacts_count(project_id, filter: filter)
  end
end
