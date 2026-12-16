defmodule Keila.Tracking.CampaignTotal do
  @moduledoc """
  Opens and clicks of a campaign that are past the retention period, as sums
  (Eventletter).
  """
  use Ecto.Schema

  @primary_key false
  schema "tracking_campaign_totals" do
    field(:campaign_id, Keila.Mailings.Campaign.Id, primary_key: true)
    field(:opened, :integer, default: 0)
    field(:clicked, :integer, default: 0)
  end
end
