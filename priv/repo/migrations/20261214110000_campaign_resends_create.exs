defmodule Keila.Repo.Migrations.CampaignResendsCreate do
  use Ecto.Migration

  # Sending a sent campaign to more recipients. Only adds a new table;
  # existing Keila tables are not changed.

  def change do
    create table("campaign_resends") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :campaign_id, references("mailings_campaigns", on_delete: :delete_all), null: false
      add :user_id, references("users", on_delete: :nilify_all)
      add :segment_id, references("contacts_segments", on_delete: :nilify_all)
      add :segment_name, :string
      add :recipients_count, :integer, null: false
      add :changed_addresses_count, :integer, null: false, default: 0

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index("campaign_resends", [:campaign_id])
  end
end
