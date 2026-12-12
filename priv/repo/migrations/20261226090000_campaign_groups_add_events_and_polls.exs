defmodule Keila.Repo.Migrations.CampaignGroupsAddEventsAndPolls do
  use Ecto.Migration

  # Events and date polls in dossiers (ADR 0023). Only adds new tables.
  def change do
    for {table, column, references} <- [
          {:campaign_group_events, :event_id, :events_events},
          {:campaign_group_polls, :poll_id, :polls}
        ] do
      create table(table, primary_key: false) do
        add :group_id, references(:campaign_groups, on_delete: :delete_all), null: false
        add column, references(references, on_delete: :delete_all), null: false
        add :inserted_at, :utc_datetime, null: false, default: fragment("now()")
      end

      create unique_index(table, [:group_id, column])
      create index(table, [column])
    end
  end
end
