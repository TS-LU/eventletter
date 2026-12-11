defmodule Keila.Repo.Migrations.UserSeenVersionsCreate do
  use Ecto.Migration

  # Users who exist before this migration have used 0.3.7 or older. They are
  # marked as having seen 0.3.7, so the "What's new" window of the next
  # version opens once for them. On a new installation there are no users
  # yet; new users never see the window of the version they start with.
  def up do
    create table(:user_seen_versions) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :version, :string, null: false
      add :seen_at, :utc_datetime, null: false
    end

    create unique_index(:user_seen_versions, [:user_id, :version])

    execute("""
    INSERT INTO user_seen_versions (user_id, version, seen_at)
    SELECT id, '0.3.7', now() FROM users
    """)
  end

  def down do
    drop table(:user_seen_versions)
  end
end
