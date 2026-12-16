defmodule Keila.Repo.Migrations.MailingsAddMessageRetry do
  use Ecto.Migration

  def change do
    # An email the mail server asked to send later (4xx).
    alter table(:messages) do
      add :send_attempts, :integer, null: false, default: 0
      add :retry_at, :utc_datetime
    end
  end
end
