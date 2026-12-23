defmodule Keila.Repo.Migrations.CreateBackupDownloadLog do
  use Ecto.Migration

  # Who downloaded the encrypted backup, or tried to (ADR 0024). Entries are
  # deleted after twelve months.
  def change do
    create table("backup_download_log") do
      add :user_id, references("users", on_delete: :nilify_all)
      add :user_email, :string, null: false
      add :result, :string, null: false

      timestamps(updated_at: false, type: :utc_datetime_usec)
    end

    create index("backup_download_log", [:inserted_at])
  end
end
