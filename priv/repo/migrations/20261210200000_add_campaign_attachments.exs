defmodule Keila.Repo.Migrations.AddCampaignAttachments do
  use Ecto.Migration

  # ADR 0005: the private file store also holds files of campaigns.
  def change do
    alter table("events_attachments") do
      modify :event_id, :bigint, null: true, from: {:bigint, null: false}
      add :campaign_id, references("mailings_campaigns", on_delete: :delete_all)
    end

    create index("events_attachments", [:campaign_id])

    create constraint("events_attachments", :events_attachments_one_owner,
             check: "(event_id IS NULL) <> (campaign_id IS NULL)"
           )
  end
end
