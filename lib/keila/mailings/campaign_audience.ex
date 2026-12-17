defmodule Keila.Mailings.CampaignAudience do
  @moduledoc """
  Who a campaign goes to, for the campaign list: the name of its segment and
  the number of recipients. For sent campaigns this is the number of messages
  that were created; otherwise it is the number of active contacts the
  segment selects now, with the same filter as the delivery.
  """
  import Ecto.Query

  alias Keila.Contacts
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
