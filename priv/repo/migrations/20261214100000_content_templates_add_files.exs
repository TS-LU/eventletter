defmodule Keila.Repo.Migrations.ContentTemplatesAddFiles do
  use Ecto.Migration

  # PDF files of content templates (ADR 0010) live in the private file store
  # of ADR 0005 with a fourth owner column.

  def up do
    alter table("events_attachments") do
      add :content_template_id, references("content_templates", on_delete: :delete_all)
    end

    create index("events_attachments", [:content_template_id])

    drop constraint("events_attachments", :events_attachments_one_owner)

    create constraint("events_attachments", :events_attachments_one_owner,
             check:
               "num_nonnulls(event_id, campaign_id, event_message_id, content_template_id) = 1"
           )
  end

  def down do
    drop constraint("events_attachments", :events_attachments_one_owner)
    execute "DELETE FROM events_attachments WHERE content_template_id IS NOT NULL"

    create constraint("events_attachments", :events_attachments_one_owner,
             check: "num_nonnulls(event_id, campaign_id, event_message_id) = 1"
           )

    drop index("events_attachments", [:content_template_id])

    alter table("events_attachments") do
      remove :content_template_id
    end
  end
end
