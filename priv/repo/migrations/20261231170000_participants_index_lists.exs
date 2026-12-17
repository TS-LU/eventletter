defmodule Keila.Repo.Migrations.ParticipantsIndexLists do
  use Ecto.Migration

  # Eventletter: the whole list of an event or poll, rows without contact too.
  @disable_ddl_transaction true
  @disable_migration_lock true

  def change do
    create index(:events_participants, [:event_id], concurrently: true)
    create index(:poll_participants, [:poll_id, :inserted_at, :id], concurrently: true)
  end
end
