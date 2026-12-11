defmodule Keila.CampaignGroups.Group do
  @moduledoc """
  A named group of campaigns in a project. Campaigns are linked through
  `campaign_group_members`; a campaign can be in several groups.
  """
  use Keila.Schema, prefix: "mcg"

  schema "campaign_groups" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    field(:name, :string)
    field(:position, :integer, default: 0)

    many_to_many(:campaigns, Keila.Mailings.Campaign,
      join_through: "campaign_group_members",
      join_keys: [group_id: :id, campaign_id: :id]
    )

    timestamps()
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t(t())
  def changeset(group \\ %__MODULE__{}, params) do
    group
    |> cast(params, [:name, :position])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name])
    |> validate_length(:name, max: 80)
    |> unique_constraint(:name, name: :campaign_groups_project_id_name_index)
  end
end
