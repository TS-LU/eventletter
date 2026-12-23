defmodule Keila.Repo.Migrations.UserPasskeysAddSignInAlone do
  use Ecto.Migration

  # Whether a passkey may sign in without email address and password
  # (ADR 0039). Passkeys that exist were added as a second step only and keep
  # that use.

  def change do
    alter table("user_passkeys") do
      add :sign_in_alone, :boolean, null: false, default: false
    end
  end
end
