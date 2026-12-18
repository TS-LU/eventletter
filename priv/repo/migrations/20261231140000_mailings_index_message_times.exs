defmodule Keila.Repo.Migrations.MailingsIndexMessageTimes do
  use Ecto.Migration

  # Eventletter: numbers of sent and failed emails in a time span (ADR 0036).
  @disable_ddl_transaction true
  @disable_migration_lock true

  def up do
    ensure_index(
      index(:messages, [:sent_at],
        where: "sent_at IS NOT NULL",
        name: :messages_sent_at,
        concurrently: true
      )
    )

    ensure_index(
      index(:messages, [:failed_at],
        where: "failed_at IS NOT NULL",
        name: :messages_failed_at,
        concurrently: true
      )
    )
  end

  def down do
    drop_if_exists(
      index(:messages, [:failed_at],
        where: "failed_at IS NOT NULL",
        name: :messages_failed_at,
        concurrently: true
      )
    )

    drop_if_exists(
      index(:messages, [:sent_at],
        where: "sent_at IS NOT NULL",
        name: :messages_sent_at,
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
