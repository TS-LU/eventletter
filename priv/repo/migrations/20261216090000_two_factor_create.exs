defmodule Keila.Repo.Migrations.TwoFactorCreate do
  use Ecto.Migration

  # Two-factor sign-in (ADR 0013): one authenticator secret per user and the
  # hashed recovery codes. Both are deleted with the user.

  def change do
    create table("user_second_factors") do
      add :user_id, references("users", on_delete: :delete_all), null: false
      add :encrypted_secret, :binary, null: false
      add :confirmed_at, :utc_datetime
      add :last_used_step, :bigint
      add :failed_attempts, :integer, null: false, default: 0
      add :locked_until, :utc_datetime

      timestamps()
    end

    create unique_index("user_second_factors", [:user_id])

    create table("user_recovery_codes") do
      add :user_id, references("users", on_delete: :delete_all), null: false
      add :code_hash, :string, null: false
      add :used_at, :utc_datetime

      timestamps()
    end

    create index("user_recovery_codes", [:user_id])
  end
end
