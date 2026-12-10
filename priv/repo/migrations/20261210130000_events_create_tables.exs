defmodule Keila.Repo.Migrations.EventsCreateTables do
  use Ecto.Migration

  # Events module (ADR 0002). Only adds new tables; existing Keila tables are
  # not changed.

  def change do
    create table("events_types") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :reply_mode, :integer, null: false, default: 0
      add :allow_maybe, :boolean, null: false, default: false
      add :reply_deadline_hours, :integer
      add :language, :string
      add :sender_id, references("mailings_senders", on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index("events_types", [:project_id])

    create table("events_events") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :type_id, references("events_types", on_delete: :nilify_all)
      add :sender_id, references("mailings_senders", on_delete: :nilify_all)

      add :title, :string, null: false
      add :description, :text
      add :location, :string
      add :external_url, :string
      add :starts_at, :utc_datetime, null: false
      add :ends_at, :utc_datetime
      add :time_zone, :string, null: false
      add :all_day, :boolean, null: false, default: false

      add :reply_mode, :integer, null: false, default: 0
      add :allow_maybe, :boolean, null: false, default: false
      add :visibility, :integer, null: false, default: 0
      add :reply_deadline, :utc_datetime
      add :change_deadline, :utc_datetime
      add :capacity, :integer
      add :language, :string

      add :state, :integer, null: false, default: 0
      add :version, :integer, null: false, default: 1
      add :invitations_sent_at, :utc_datetime
      add :cancelled_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create index("events_events", [:project_id, :starts_at])

    create table("events_participants") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :event_id, references("events_events", on_delete: :delete_all), null: false
      add :contact_id, references("contacts", on_delete: :nilify_all)

      add :state, :integer, null: false
      add :guest_count, :integer, null: false, default: 0
      add :replied_at, :utc_datetime
      add :replied_by, :integer
      add :attendance, :integer
      add :link_version, :integer, null: false, default: 1

      timestamps(type: :utc_datetime)
    end

    create unique_index("events_participants", [:event_id, :contact_id],
             where: "contact_id IS NOT NULL"
           )

    create index("events_participants", [:contact_id])

    create table("events_notifications") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :event_id, references("events_events", on_delete: :delete_all), null: false
      add :participant_id, references("events_participants", on_delete: :delete_all), null: false

      add :kind, :integer, null: false
      add :event_version, :integer, null: false
      add :dedupe_key, :string, null: false
      add :state, :integer, null: false, default: 0
      add :attempts, :integer, null: false, default: 0
      add :message_id, references("messages", on_delete: :nilify_all)
      add :sent_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index("events_notifications", [:dedupe_key])
    create index("events_notifications", [:event_id, :state])

    create table("events_audit_entries") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :event_id, references("events_events", on_delete: :delete_all), null: false
      add :participant_id, references("events_participants", on_delete: :nilify_all)

      add :actor_type, :integer, null: false
      add :actor_id, :string
      add :action, :string, null: false
      add :old_state, :string
      add :new_state, :string

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index("events_audit_entries", [:event_id, :inserted_at])
  end
end
