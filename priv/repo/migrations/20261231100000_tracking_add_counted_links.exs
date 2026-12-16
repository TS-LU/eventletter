defmodule Keila.Repo.Migrations.TrackingAddCountedLinks do
  use Ecto.Migration

  def up do
    # Clicks per link and day, and nothing that points to a reader.
    create table(:tracking_link_counts, primary_key: false) do
      add :link_id, references(:tracking_links, on_delete: :delete_all),
        null: false,
        primary_key: true

      add :campaign_id, references(:mailings_campaigns, on_delete: :delete_all), null: false
      add :day, :date, null: false, primary_key: true
      add :count, :integer, null: false, default: 0
    end

    create index(:tracking_link_counts, [:campaign_id])

    alter table(:project_settings) do
      add :tracking_level, :string
    end

    # Until now "off" was written into every new campaign. An empty value means
    # "as the project says"; a campaign can still be set to "off".
    execute """
    UPDATE mailings_campaigns SET settings = settings - 'tracking'
    WHERE settings->>'tracking' = 'off'
    """
  end

  def down do
    alter table(:project_settings) do
      remove :tracking_level
    end

    drop table(:tracking_link_counts)
  end
end
