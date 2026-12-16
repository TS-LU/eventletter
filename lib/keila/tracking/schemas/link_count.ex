defmodule Keila.Tracking.LinkCount do
  @moduledoc """
  How often a link of a campaign was clicked on one day (Eventletter). The row
  holds no time, no address and nothing about a reader.
  """
  use Ecto.Schema

  @primary_key false
  schema "tracking_link_counts" do
    field(:link_id, Keila.Tracking.Link.Id, primary_key: true)
    field(:campaign_id, Keila.Mailings.Campaign.Id)
    field(:day, :date, primary_key: true)
    field(:count, :integer)
  end
end
