defmodule Keila.InstanceKeys do
  @moduledoc """
  Keys for the whole instance, for monitoring and operation (ADR 0036).

  An instance key is not a project key (`Keila.Auth.ApiKeyRights`). It has its
  own scope, is only accepted below `/api/admin/v1` and has no right that
  touches personal data or content.

  A key starts with `eli_`. Only the hash of the random part is stored, so the
  key is shown once, when it is created.
  """

  import Ecto.Query
  alias Keila.Auth
  alias Keila.Auth.Token
  alias Keila.InstanceKeys.{Cidr, Event}
  alias Keila.Repo

  @scope "instance_api"
  @prefix "eli_"
  @rights ["status", "metrics", "sending", "maintenance"]
  @lifetimes [30, 90, 365]
  @default_lifetime 90
  @name_length 3..60

  @type origin :: :web | :command_line

  def rights(), do: @rights
  def lifetimes(), do: @lifetimes
  def default_lifetime(), do: @default_lifetime

  @doc "Whether the interfaces below `/api/admin/v1` are switched on."
  def enabled?(), do: config(:enabled, false)

  @doc "Requests a key may make per minute. 0 means no limit."
  def rate_limit_per_minute(), do: config(:rate_limit_per_minute, 60)

  @doc "Days the history is kept."
  def log_days(), do: config(:log_days, 180)

  @doc """
  Creates a key. The key is in the `key` field of the returned token and cannot
  be read again.

  `attrs` has `:name`, `:rights` (list), `:days` (30, 90 or 365),
  `:allowed_cidrs` (list, empty means every address) and `:user_id`. A key
  without a user was created on the command line.
  """
  @spec create(map()) :: {:ok, Token.t()} | {:error, :name | :rights | :days | :allowed_cidrs}
  def create(attrs) do
    name = attrs |> Map.get(:name, "") |> to_string() |> String.trim()
    rights = List.wrap(Map.get(attrs, :rights, ["status"]))
    days = Map.get(attrs, :days, @default_lifetime)
    cidrs = attrs |> Map.get(:allowed_cidrs, []) |> Enum.map(&String.trim/1)
    cidrs = Enum.reject(cidrs, &(&1 == ""))
    user_id = Map.get(attrs, :user_id)

    cond do
      String.length(name) not in @name_length -> {:error, :name}
      rights == [] or Enum.any?(rights, &(&1 not in @rights)) -> {:error, :rights}
      days not in @lifetimes -> {:error, :days}
      Enum.any?(cidrs, &(Cidr.parse(&1) == :error)) -> {:error, :allowed_cidrs}
      true -> insert(name, Enum.filter(@rights, &(&1 in rights)), days, cidrs, user_id)
    end
  end

  defp insert(name, rights, days, cidrs, user_id) do
    Repo.transaction(fn ->
      {:ok, token} =
        Auth.create_token(%{
          scope: @scope,
          user_id: user_id,
          expires_at: DateTime.utc_now(:second) |> DateTime.add(days, :day),
          data: %{"name" => name, "rights" => rights, "allowed_cidrs" => cidrs}
        })

      key = @prefix <> token.key
      data = Map.put(token.data, "hint", String.slice(key, 0, 8))
      token = token |> Ecto.Changeset.change(data: data) |> Repo.update!()
      log(token, "created", Enum.join(rights, ","))
      %{token | key: key}
    end)
  end

  @doc "All keys, the newest first, also expired ones."
  def list() do
    from(t in Token,
      where: t.scope == @scope,
      order_by: [desc: t.inserted_at, desc: t.id],
      preload: :user
    )
    |> Repo.all()
  end

  @doc "Removes a key. It is refused from now on."
  @spec revoke(Token.id()) :: :ok
  def revoke(id) do
    with %Token{} = token <- Repo.one(from t in Token, where: t.id == ^id and t.scope == @scope),
         {:ok, _} <- Repo.delete(token) do
      log(token, "revoked")
    end

    :ok
  end

  # Called inside the transaction that changes a password or removes a user.
  def revoke_owned(user_id) do
    {_, tokens} =
      from(t in Token,
        where: t.user_id == ^user_id and t.scope == @scope,
        select: %{id: t.id, data: t.data}
      )
      |> Repo.delete_all()

    Enum.each(tokens || [], &log(&1, "revoked"))
  end

  def expired?(%Token{expires_at: expires_at}),
    do: DateTime.compare(expires_at, DateTime.utc_now()) == :lt

  @doc """
  Checks a key sent from the address `ip`.

  A key from the web interface is only valid while the person who created it is
  an administrator of the instance.
  """
  @spec authenticate(String.t(), String.t()) ::
          {:ok, Token.t()} | {:error, :invalid | :expired | :address | :owner}
  def authenticate(@prefix <> random, ip) do
    with {:ok, bytes} <- Base.url_decode64(random, padding: false),
         hash = :crypto.hash(:sha256, bytes),
         %Token{} = token <-
           Repo.one(from t in Token, where: t.scope == @scope and t.stored_key == ^hash) do
      cond do
        expired?(token) -> expired(token)
        not owner_allowed?(token) -> {:error, :owner}
        not address_allowed?(token, ip) -> {:error, :address}
        true -> {:ok, touch(token)}
      end
    else
      _ -> {:error, :invalid}
    end
  end

  def authenticate(_key, _ip), do: {:error, :invalid}

  @doc "Whether the key has the right."
  def right?(%Token{data: %{"rights" => rights}}, right), do: right in rights
  def right?(_token, _right), do: false

  defp owner_allowed?(%{user_id: nil}), do: true

  defp owner_allowed?(%{user_id: user_id}),
    do: Auth.has_permission?(user_id, Auth.root_group().id, "administer_keila")

  defp address_allowed?(%{data: %{"allowed_cidrs" => [_ | _] = cidrs}}, ip),
    do: Cidr.member?(ip, cidrs)

  defp address_allowed?(_token, _ip), do: true

  # Written to the history once per key.
  defp expired(token) do
    {count, _} =
      from(t in Token,
        where: t.id == ^token.id and fragment("NOT ? \\? 'expiry_logged'", t.data),
        update: [set: [data: fragment("? || '{\"expiry_logged\": true}'::jsonb", t.data)]]
      )
      |> Repo.update_all([])

    if count == 1, do: log(token, "expired")
    {:error, :expired}
  end

  # The time of last use is written at most once an hour.
  defp touch(token) do
    now = DateTime.utc_now(:second)

    if recent?(token.data["last_used_at"], now) do
      token
    else
      data = Map.put(token.data, "last_used_at", DateTime.to_iso8601(now))
      token |> Ecto.Changeset.change(data: data) |> Repo.update!()
    end
  end

  defp recent?(nil, _now), do: false

  defp recent?(value, now) do
    {:ok, last, _} = DateTime.from_iso8601(value)
    DateTime.diff(now, last) < 3600
  end

  @doc "Adds an entry to the history."
  def log(token, action, detail \\ nil) do
    Repo.insert!(%Event{
      token_id: token && token_number(token.id),
      key_hint: token && token.data["hint"],
      action: action,
      detail: detail,
      inserted_at: DateTime.utc_now(:second)
    })

    :ok
  end

  @doc "Counts a refused request. There is one entry per hour, without addresses."
  def log_refused() do
    now = DateTime.utc_now(:second)
    hour = %{now | minute: 0, second: 0}

    Repo.insert!(%Event{action: "refused", inserted_at: hour},
      on_conflict: [inc: [count: 1]],
      conflict_target: {:unsafe_fragment, "(inserted_at) WHERE action = 'refused'"}
    )

    :ok
  end

  @doc "The latest entries of the history."
  def events(limit \\ 100) do
    from(e in Event, order_by: [desc: e.inserted_at, desc: e.id], limit: ^limit)
    |> Repo.all()
  end

  @doc "Removes entries older than the retention time."
  def purge_events(now \\ DateTime.utc_now(:second)) do
    cutoff = DateTime.add(now, -log_days(), :day)
    from(e in Event, where: e.inserted_at < ^cutoff) |> Repo.delete_all()
  end

  defp token_number(id) do
    {:ok, number} = Token.Id.dump(id)
    number
  end

  defp config(key, default),
    do: Application.get_env(:keila, __MODULE__, []) |> Keyword.get(key, default)
end
