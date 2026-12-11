defmodule Keila.WhatsNew.SeenVersion do
  @moduledoc """
  Remembers which version's "What's new" window a user has seen.
  """
  use Keila.Schema, prefix: "wnv"

  schema "user_seen_versions" do
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:version, :string)
    field(:seen_at, :utc_datetime)
  end
end
