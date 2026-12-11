defmodule Keila.Repo.Migrations.CampaignGroupsCreate do
  use Ecto.Migration

  # Groups of campaigns per project, for filtering and statistics. A campaign
  # can be in several groups. Keila's campaign table is not changed.
  def change do
    create table(:campaign_groups) do
      add :project_id, references(:projects, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :position, :integer, null: false, default: 0

      timestamps()
    end

    create unique_index(:campaign_groups, [:project_id, "lower(name)"],
             name: :campaign_groups_project_id_name_index
           )

    create table(:campaign_group_members, primary_key: false) do
      add :group_id, references(:campaign_groups, on_delete: :delete_all), null: false
      add :campaign_id, references(:mailings_campaigns, on_delete: :delete_all), null: false
      add :inserted_at, :utc_datetime, null: false, default: fragment("now()")
    end

    create unique_index(:campaign_group_members, [:group_id, :campaign_id])
    create index(:campaign_group_members, [:campaign_id])
  end
end
