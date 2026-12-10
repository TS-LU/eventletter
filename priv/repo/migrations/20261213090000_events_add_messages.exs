defmodule Keila.Repo.Migrations.EventsAddMessages do
  use Ecto.Migration

  # Messages to a group of participants (ADR 0009, step 2). A message has an
  # optional PDF, kept in the private file store next to the files of events
  # and campaigns, and is sent through the event outbox.

  def up do
    create table("events_messages") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :event_id, references("events_events", on_delete: :delete_all), null: false

      add :group, :integer, null: false
      add :subject, :string, null: false
      add :body, :text, null: false
      add :state, :integer, null: false, default: 0
      add :sent_at, :utc_datetime
      add :sent_count, :integer

      timestamps(type: :utc_datetime)
    end

    create index("events_messages", [:event_id])

    alter table("events_notifications") do
      add :event_message_id, references("events_messages", on_delete: :nilify_all)
    end

    alter table("events_attachments") do
      add :event_message_id, references("events_messages", on_delete: :delete_all)
    end

    create index("events_attachments", [:event_message_id])

    drop constraint("events_attachments", :events_attachments_one_owner)

    create constraint("events_attachments", :events_attachments_one_owner,
             check: "num_nonnulls(event_id, campaign_id, event_message_id) = 1"
           )
  end

  def down do
    drop constraint("events_attachments", :events_attachments_one_owner)
    execute "DELETE FROM events_attachments WHERE event_message_id IS NOT NULL"

    create constraint("events_attachments", :events_attachments_one_owner,
             check: "(event_id IS NULL) <> (campaign_id IS NULL)"
           )

    drop index("events_attachments", [:event_message_id])

    alter table("events_attachments") do
      remove :event_message_id
    end

    alter table("events_notifications") do
      remove :event_message_id
    end

    drop table("events_messages")
  end
end
