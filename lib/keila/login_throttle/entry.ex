defmodule Keila.LoginThrottle.Entry do
  @moduledoc """
  Failed sign-in attempts of one email address or one IP address. The key is
  a SHA-256 hash, so neither is stored in plain text.
  """
  use Ecto.Schema

  schema "login_throttles" do
    field(:key, :string)
    field(:failures, :integer, default: 0)
    field(:locks, :integer, default: 0)
    field(:window_start, :utc_datetime)
    field(:locked_until, :utc_datetime)
    field(:notified_at, :utc_datetime)
  end
end
