defmodule Keila.Repo.Migrations.CleanupAndOverviewIndexes do
  use Ecto.Migration

  # Indexes for the daily clean-up, the project home page and the erasure of a
  # person. Built without blocking writes.
  @disable_ddl_transaction true
  @disable_migration_lock true

  def change do
    create index(:messages, [:project_id],
             name: :messages_tracked_project_index,
             where: "opened_at IS NOT NULL OR clicked_at IS NOT NULL",
             concurrently: true
           )

    create index(:messages, [:project_id, "lower(recipient_email)"],
             name: :messages_project_recipient_index,
             concurrently: true
           )

    create index(:tracking_clicks, [:inserted_at], concurrently: true)
    create index(:contacts_events, [:inserted_at], concurrently: true)
    create index(:events_participants, [:project_id], concurrently: true)
    create index(:poll_participants, [:project_id], concurrently: true)
    create index(:login_throttles, [:window_start], concurrently: true)
  end
end
