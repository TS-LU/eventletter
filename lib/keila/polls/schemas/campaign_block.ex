defmodule Keila.Polls.CampaignBlock do
  @moduledoc """
  A poll that was inserted into a newsletter, as it was at that moment. See
  `Keila.Polls.CampaignBlocks`.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key false
  schema "campaign_poll_blocks" do
    field(:campaign_id, Keila.Mailings.Campaign.Id, primary_key: true)
    field(:poll_id, Keila.Polls.Poll.Id, primary_key: true)

    field(:title, :string)
    field(:location, :string)
    field(:time_zone, :string)
    field(:closes_at, :utc_datetime)
    field(:options_digest, :string)
  end
end
