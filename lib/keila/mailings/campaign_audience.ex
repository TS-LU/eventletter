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
  def get(%Campaign{} = campaign) do
    segment =
      if campaign.segment_id,
        do: Contacts.get_project_segment(campaign.project_id, campaign.segment_id)

    %{segment_name: segment && segment.name, count: count(campaign, segment)}
  end

  defp count(%Campaign{sent_at: %DateTime{}, id: id}, _segment) do
    from(m in Message, where: m.campaign_id == ^id) |> Repo.aggregate(:count)
  end

  defp count(%Campaign{} = campaign, segment) do
    segment_filter = Keila.Events.Registrations.audience_filter(segment)
    filter = %{"$and" => [segment_filter, %{"status" => "active"}]}
    Contacts.get_project_contacts_count(campaign.project_id, filter: filter)
  end
end
