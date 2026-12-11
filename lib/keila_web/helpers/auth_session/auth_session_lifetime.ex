defmodule KeilaWeb.AuthSession.Lifetime do
  @moduledoc """
  Sliding lifetime of the `web.session` token.

  A session lasts one day, or `SESSION_DAYS` (default 14) when the user
  chose to stay signed in on this device. Each request inside the second
  half of that window moves the expiry forward by a full window, so the
  token is written at most once per half window and never more than once
  an hour. No session lasts longer than `SESSION_MAX_DAYS` (default 30)
  after sign-in.

  The choice and the absolute limit are kept in the token's `data`:
  `"remember"` (boolean) and `"max_until"` (Unix seconds).
  """
  import Ecto.Query
  alias Keila.Auth.Token
  alias Keila.Repo

  @day 24 * 60 * 60
  @min_step 60 * 60

  @doc "Maximum number of days a session can last. The cookie lives as long."
  @spec cookie_max_days() :: pos_integer()
  def cookie_max_days, do: 30

  @doc "Attributes for a new `web.session` token."
  @spec token_attrs(boolean(), DateTime.t()) :: map()
  def token_attrs(remember?, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)
    max_until = DateTime.add(now, max_days() * @day, :second)

    %{
      expires_at: now |> DateTime.add(window(remember?), :second) |> earliest(max_until),
      data: %{"remember" => remember?, "max_until" => DateTime.to_unix(max_until)}
    }
  end

  @doc "Whether the user chose to stay signed in when this token was created."
  @spec remember?(Token.t() | nil) :: boolean()
  def remember?(%Token{data: %{"remember" => true}}), do: true
  def remember?(_token), do: false

  @doc """
  Moves the expiry of `token` forward when less than half of its window is
  left. Returns the token, updated or not.
  """
  @spec extend(Token.t(), DateTime.t()) :: Token.t()
  def extend(%Token{} = token, now \\ DateTime.utc_now()) do
    window = window(remember?(token))
    left = DateTime.diff(token.expires_at, now, :second)
    new_expires_at = now |> DateTime.add(window, :second) |> earliest(max_until(token))
    step = DateTime.diff(new_expires_at, token.expires_at, :second)

    if left < div(window, 2) and step >= @min_step do
      new_expires_at = DateTime.truncate(new_expires_at, :second)

      from(t in Token, where: t.id == ^token.id)
      |> Repo.update_all(set: [expires_at: new_expires_at])

      %Token{token | expires_at: new_expires_at}
    else
      token
    end
  end

  defp window(true), do: min(days(), max_days()) * @day
  defp window(_remember?), do: @day

  # Tokens from before this module have no absolute limit in their data.
  defp max_until(%Token{data: %{"max_until" => unix}}) when is_integer(unix),
    do: DateTime.from_unix!(unix)

  defp max_until(%Token{inserted_at: inserted_at}),
    do: DateTime.add(inserted_at, max_days() * @day, :second)

  defp earliest(a, b), do: if(DateTime.compare(a, b) == :gt, do: b, else: a)

  defp days, do: config(:days, 14)
  defp max_days, do: config(:max_days, cookie_max_days()) |> min(cookie_max_days())

  defp config(key, default) do
    Application.get_env(:keila, __MODULE__, []) |> Keyword.get(key, default)
  end
end
