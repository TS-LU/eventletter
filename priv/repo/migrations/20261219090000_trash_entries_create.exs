defmodule Keila.Repo.Migrations.TrashEntriesCreate do
  use Ecto.Migration

  # Deleted contacts, campaigns, draft events and draft polls are kept here
  # for 30 days as a JSON copy of their rows, so they can be restored.
  def change do
    create table(:trash_entries) do
      add :project_id, references(:projects, on_delete: :delete_all), null: false
      add :kind, :string, null: false
      add :item_id, :bigint, null: false
      add :label, :text
      add :snapshot, :jsonb, null: false
      add :deleted_at, :utc_datetime, null: false
      add :expires_at, :utc_datetime, null: false
    end

    create index(:trash_entries, [:project_id, :deleted_at])
    create index(:trash_entries, [:expires_at])
  end
end
