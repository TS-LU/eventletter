defmodule Keila.Repo.Migrations.CampaignPollBlocksCreate do
  use Ecto.Migration

  def change do
    # `poll_id` has no foreign key: when the poll is deleted, the newsletter
    # still has to say that its text is out of date.
    create table(:campaign_poll_blocks, primary_key: false) do
      add :campaign_id, references(:mailings_campaigns, on_delete: :delete_all), primary_key: true
      add :poll_id, :bigint, primary_key: true
      add :title, :string, null: false
      add :location, :text
      add :time_zone, :string, null: false
      add :closes_at, :utc_datetime
      add :options_digest, :string, null: false
    end
  end
end
