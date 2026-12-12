defmodule Keila.Repo.Migrations.UserPasskeysCreate do
  use Ecto.Migration

  # Passkeys as a further second factor (ADR 0014). The public key is stored as an
  # Erlang term; a passkey is deleted with its user.

  def change do
    create table("user_passkeys") do
      add :user_id, references("users", on_delete: :delete_all), null: false
      add :credential_id, :binary, null: false
      add :public_key, :binary, null: false
      add :sign_count, :bigint, null: false, default: 0
      add :name, :string, null: false
      add :last_used_at, :utc_datetime

      timestamps()
    end

    create unique_index("user_passkeys", [:credential_id])
    create index("user_passkeys", [:user_id])
  end
end
