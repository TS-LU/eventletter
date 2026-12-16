defmodule Keila.Auth.ApiKeyRights do
  @moduledoc """
  What an API key may do (ADR 0034), kept in the data of its token.

  - `read`: read requests
  - `write`: create, change and delete
  - `send`: send or schedule campaigns and send single emails

  A key created before rights existed has none stored and may do everything.
  A new key only reads unless more is chosen, and expires after
  90 days (ADR 0034).
  """

  @all ["read", "write", "send"]
  @lifetime_days 90

  @doc "All rights, in the order they are shown."
  def all, do: @all

  @doc "The rights of a new key: `read`, plus the known rights in `chosen`."
  @spec for_new_key([String.t()]) :: [String.t()]
  def for_new_key(chosen), do: Enum.filter(@all, &(&1 == "read" or &1 in chosen))

  @doc "When a key created now expires."
  def expires_at do
    DateTime.utc_now(:second) |> DateTime.add(@lifetime_days, :day)
  end

  @doc "The rights of a key."
  @spec of(Keila.Auth.Token.t()) :: [String.t()]
  def of(%{data: %{"rights" => rights}}) when is_list(rights), do: rights
  def of(_token), do: @all
end
