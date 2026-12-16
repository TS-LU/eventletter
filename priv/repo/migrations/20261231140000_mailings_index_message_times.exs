defmodule Keila.Repo.Migrations.MailingsIndexMessageTimes do
  use Ecto.Migration

  # Eventletter: numbers of sent and failed emails in a time span (ADR 0036).
  @disable_ddl_transaction true
  @disable_migration_lock true

  def change do
    create index(:messages, [:sent_at],
             where: "sent_at IS NOT NULL",
             name: :messages_sent_at,
             concurrently: true
           )

    create index(:messages, [:failed_at],
             where: "failed_at IS NOT NULL",
             name: :messages_failed_at,
             concurrently: true
           )
  end
end
