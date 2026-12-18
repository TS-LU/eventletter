defmodule Keila.Repo.Migrations.PollNotificationsMessageIndex do
  use Ecto.Migration

  @disable_ddl_transaction true
  @disable_migration_lock true

  def up do
    ensure_index(
      index(:poll_notifications, [:message_id],
        name: :poll_notifications_message_id_index,
        where: "message_id IS NOT NULL",
        concurrently: true
      )
    )
  end

  def down do
    drop_if_exists(
      index(:poll_notifications, [:message_id],
        name: :poll_notifications_message_id_index,
        where: "message_id IS NOT NULL",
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
