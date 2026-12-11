defmodule Keila.TwoFactor.RecoveryCode do
  @moduledoc """
  One recovery code of a user (ADR 0013), stored only as an Argon2 hash.
  A code works once; `used_at` is set when it was used.
  """
  use Keila.Schema, prefix: "urc"

  schema "user_recovery_codes" do
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:code_hash, :string)
    field(:used_at, :utc_datetime)

    timestamps()
  end
end
