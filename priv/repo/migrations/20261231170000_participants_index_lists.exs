defmodule Keila.Repo.Migrations.ParticipantsIndexLists do
  use Ecto.Migration

  # Eventletter: the whole list of an event or poll, rows without contact too.
  @disable_ddl_transaction true
  @disable_migration_lock true

  def up do
    ensure_index(
      index(:events_participants, [:event_id],
        name: :events_participants_event_id_index,
        concurrently: true
      )
    )

    ensure_index(
      index(:poll_participants, [:poll_id, :inserted_at, :id],
        name: :poll_participants_poll_id_inserted_at_id_index,
        concurrently: true
      )
    )
  end

  def down do
    drop_if_exists(
      index(:poll_participants, [:poll_id, :inserted_at, :id],
        name: :poll_participants_poll_id_inserted_at_id_index,
        concurrently: true
      )
    )

    drop_if_exists(
      index(:events_participants, [:event_id],
        name: :events_participants_event_id_index,
        concurrently: true
      )
    )
  end

  defp ensure_index(definition) do
    sql = """
    SELECT indisvalid FROM pg_index
    WHERE indexrelid = to_regclass($1::text) AND indrelid = to_regclass($2::text)
    """

    name = to_string(definition.name)
    table = to_string(definition.table)
    %{rows: rows} = repo().query!(sql, [name, table])

    # An interrupted CREATE INDEX CONCURRENTLY can leave an invalid index.
    if rows == [[false]], do: drop_if_exists(definition)
    create_if_not_exists(definition)
  end
end
