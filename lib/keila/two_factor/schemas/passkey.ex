defmodule Keila.TwoFactor.Passkey do
  @moduledoc """
  One passkey of a user (ADR 0014). The public key (a COSE key) is
  stored as an Erlang term and read back with `[:safe]`.

  A passkey is a second factor after the password. With `sign_in_alone` it
  also signs in without email address and password (ADR 0039).
  """
  use Keila.Schema, prefix: "upk"

  schema "user_passkeys" do
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:credential_id, :binary)
    field(:public_key, :binary)
    field(:sign_count, :integer, default: 0)
    field(:name, :string)
    field(:last_used_at, :utc_datetime)
    field(:sign_in_alone, :boolean, default: false)

    timestamps()
  end
end
