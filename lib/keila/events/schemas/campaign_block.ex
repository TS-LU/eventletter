defmodule Keila.Events.CampaignBlock do
  @moduledoc """
  An event that was inserted into a newsletter, as it was at that moment. See
  `Keila.Events.CampaignBlocks`.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key false
  schema "campaign_event_blocks" do
    field(:campaign_id, Keila.Mailings.Campaign.Id, primary_key: true)
    field(:event_id, Keila.Events.Event.Id, primary_key: true)

    field(:title, :string)
    field(:starts_at, :utc_datetime)
    field(:ends_at, :utc_datetime)
    field(:time_zone, :string)
    field(:all_day, :boolean)
    field(:location, :string)
    field(:meeting_point, :string)
    field(:button, Ecto.Enum, values: [:register, :link, :none])
    field(:button_url, :string)
  end
end
