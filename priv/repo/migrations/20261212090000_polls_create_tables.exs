defmodule Keila.Repo.Migrations.PollsCreateTables do
  use Ecto.Migration

  # Date polls (ADR 0007). Only adds new tables; existing Keila tables are
  # not changed.

  def change do
    create table("polls") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :sender_id, references("mailings_senders", on_delete: :nilify_all)
      add :template_id, references("templates", on_delete: :nilify_all)

      add :title, :string, null: false
      add :description, :text
      add :location, :string
      add :time_zone, :string, null: false
      add :language, :string
      add :signatur, :string

      add :state, :integer, null: false, default: 0
      add :closes_at, :utc_datetime
      add :anonymous, :boolean, null: false, default: false
      add :show_names, :boolean, null: false, default: false
      add :reminders_enabled, :boolean, null: false, default: true
      add :opened_at, :utc_datetime
      add :closed_at, :utc_datetime
      add :event_id, references("events_events", on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index("polls", [:project_id])

    create table("poll_options") do
      add :poll_id, references("polls", on_delete: :delete_all), null: false
      add :starts_at, :utc_datetime, null: false
      add :ends_at, :utc_datetime
      add :all_day, :boolean, null: false, default: false
      add :position, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create index("poll_options", [:poll_id])

    alter table("polls") do
      add :chosen_option_id, references("poll_options", on_delete: :nilify_all)
    end

    create table("poll_participants") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :poll_id, references("polls", on_delete: :delete_all), null: false
      add :contact_id, references("contacts", on_delete: :nilify_all)
      add :link_version, :integer, null: false, default: 1
      add :invited_at, :utc_datetime
      add :answered_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index("poll_participants", [:poll_id, :contact_id],
             where: "contact_id IS NOT NULL"
           )

    create index("poll_participants", [:contact_id])

    # In anonymous polls `participant_id` is empty and `ballot_key` (an HMAC
    # of the participant id) lets a person change their own answers without
    # linking the answers to the person in the database.
    create table("poll_votes") do
      add :poll_id, references("polls", on_delete: :delete_all), null: false
      add :option_id, references("poll_options", on_delete: :delete_all), null: false
      add :participant_id, references("poll_participants", on_delete: :delete_all)
      add :ballot_key, :string
      add :answer, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create constraint("poll_votes", :poll_votes_one_owner,
             check: "num_nonnulls(participant_id, ballot_key) = 1"
           )

    create unique_index("poll_votes", [:option_id, :participant_id],
             where: "participant_id IS NOT NULL"
           )

    create unique_index("poll_votes", [:option_id, :ballot_key], where: "ballot_key IS NOT NULL")

    create index("poll_votes", [:poll_id])
    create index("poll_votes", [:participant_id])
  end
end
