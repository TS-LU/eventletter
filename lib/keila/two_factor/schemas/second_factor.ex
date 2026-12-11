defmodule Keila.TwoFactor.SecondFactor do
  @moduledoc """
  The authenticator secret of one user (ADR 0013). The secret is stored
  encrypted, see `Keila.TwoFactor.Vault`. Until `confirmed_at` is set the row
  is only the state of an unfinished setup and does not protect the sign-in.
  """
  use Keila.Schema, prefix: "utf"

  schema "user_second_factors" do
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:encrypted_secret, :binary)
    field(:confirmed_at, :utc_datetime)
    field(:last_used_step, :integer)
    field(:failed_attempts, :integer, default: 0)
    field(:locked_until, :utc_datetime)

    timestamps()
  end
end
