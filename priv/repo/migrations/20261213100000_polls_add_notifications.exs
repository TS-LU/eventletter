defmodule Keila.Repo.Migrations.PollsAddNotifications do
  use Ecto.Migration

  # Outbox of date poll emails (ADR 0007, step 3): invitations and reminders,
  # one row per participant and email, like `events_notifications`.

  def change do
    create table("poll_notifications") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :poll_id, references("polls", on_delete: :delete_all), null: false
      add :participant_id, references("poll_participants", on_delete: :delete_all), null: false

      add :kind, :integer, null: false
      add :dedupe_key, :string, null: false
      add :state, :integer, null: false, default: 0
      add :attempts, :integer, null: false, default: 0
      add :message_id, references("messages", on_delete: :nilify_all)
      add :sent_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index("poll_notifications", [:dedupe_key])
    create index("poll_notifications", [:poll_id, :state])
  end
end
