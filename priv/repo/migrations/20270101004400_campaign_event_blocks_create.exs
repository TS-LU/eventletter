defmodule Keila.Repo.Migrations.CampaignEventBlocksCreate do
  use Ecto.Migration

  def change do
    # `event_id` has no foreign key: when the event is deleted, the newsletter
    # still has to say that its text is out of date.
    create table(:campaign_event_blocks, primary_key: false) do
      add :campaign_id, references(:mailings_campaigns, on_delete: :delete_all), primary_key: true
      add :event_id, :bigint, primary_key: true
      add :title, :string, null: false
      add :starts_at, :utc_datetime, null: false
      add :ends_at, :utc_datetime
      add :time_zone, :string, null: false
      add :all_day, :boolean, null: false
      add :location, :text
      add :meeting_point, :text
      add :button, :string, null: false
      add :button_url, :text
    end
  end
end
