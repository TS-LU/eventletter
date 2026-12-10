defmodule Keila.CampaignResends.Resend do
  @moduledoc """
  Record of one "send to more recipients" of a sent campaign: who sent it,
  from which segment (if any) and to how many contacts.
  """
  use Keila.Schema, prefix: "mcr"

  schema "campaign_resends" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:campaign, Keila.Mailings.Campaign, type: Keila.Mailings.Campaign.Id)
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    belongs_to(:segment, Keila.Contacts.Segment, type: Keila.Contacts.Segment.Id)

    field(:segment_name, :string)
    field(:recipients_count, :integer)
    field(:changed_addresses_count, :integer, default: 0)

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
