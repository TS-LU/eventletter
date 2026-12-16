defmodule Keila.Repo.Migrations.TrackingAddRetention do
  use Ecto.Migration

  def change do
    alter table(:project_settings) do
      add :tracking_retention_days, :integer
    end

    # Opens and clicks that are older than the retention period: only the sum
    # per campaign remains.
    create table(:tracking_campaign_totals, primary_key: false) do
      add :campaign_id, references(:mailings_campaigns, on_delete: :delete_all),
        null: false,
        primary_key: true

      add :opened, :integer, null: false, default: 0
      add :clicked, :integer, null: false, default: 0
    end

    # What each run removed, in numbers only.
    create table(:tracking_cleanups) do
      add :project_id, references(:projects, on_delete: :delete_all), null: false
      add :opens, :integer, null: false
      add :clicks, :integer, null: false
      add :inserted_at, :utc_datetime, null: false
    end

    create index(:tracking_cleanups, [:project_id])
  end
end
