defmodule Keila.Repo.Migrations.AddBounceMailboxes do
  use Ecto.Migration

  def change do
    create table(:bounce_mailboxes, primary_key: false) do
      add :key, :string, primary_key: true
      add :uid_validity, :bigint, null: false
      add :last_uid, :bigint, null: false
      timestamps()
    end
  end
end
