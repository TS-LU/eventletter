defmodule Keila.LoginThrottle do
  @moduledoc """
  Slows down guessing of passwords (ADR 0013).

  Failed attempts are counted per email address and, behind a trusted
  reverse proxy, per IP address, each in its own window of 15 minutes:

  - **Email address:** 5 failures lock it for 5 minutes. Each further lock
    while the window is still open doubles the time, up to 60 minutes. A
    successful sign-in clears the counter.
  - **IP address:** 30 failures lock it for 15 minutes. With IPv6 the caller
    passes the /64 network.

  A lock is checked before the password, so a locked address is refused
  even with the right password. Unknown addresses are counted like known
  ones and get the same answer. The scope keeps the counters of the sign-in
  form and of the "forgot password" form apart.

  Keys are SHA-256 hashes of scope, kind and value, so no email address or
  IP address is stored.
  """

  import Ecto.Query
  alias Keila.LoginThrottle.Entry
  alias Keila.Repo

  @window_minutes 15
  @account_limit 5
  @account_first_lock 5
  @account_max_lock 60
  @ip_limit 30
  @ip_lock 15

  @type scope :: :login | :reset
  @type subject :: {:account, String.t()} | {:ip, String.t()}

  @doc """
  Returns `:ok` or `{:locked, minutes}` with the minutes left of the longest
  lock among `subjects`.
  """
  @spec check(scope(), [subject()], DateTime.t()) :: :ok | {:locked, pos_integer()}
  def check(scope, subjects, now \\ DateTime.utc_now()) do
    keys = Enum.map(subjects, &key(scope, &1))

    from(e in Entry, where: e.key in ^keys and e.locked_until > ^now, select: e.locked_until)
    |> Repo.all()
    |> case do
      [] -> :ok
      untils -> {:locked, minutes_left(Enum.max(untils, DateTime), now)}
    end
  end

  @doc """
  Reserves an attempt before the password is checked, so that parallel
  requests cannot try more passwords than the limit allows. In one
  transaction every counter is locked; if one of them is locked or already
  at its limit, the attempt is refused (and a lock starts where the limit is
  reached). Otherwise every counter goes up by one.

  A refusal is `{:locked, minutes, started}`, where `started` lists the
  locks that this attempt started, in the form of `settle_failure/3`.

  After the check, call `settle_failure/3` or `release/2`.
  """
  @spec reserve(scope(), [subject()], DateTime.t()) ::
          :ok | {:locked, pos_integer(), [{subject(), {:locked, DateTime.t()}}]}
  def reserve(scope, subjects, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)
    purge(now)

    {:ok, result} =
      Repo.transaction(fn ->
        entries = Enum.map(subjects, &locked_entry(scope, &1, now))

        locks =
          Enum.flat_map(entries, fn {{kind, _} = subject, entry} ->
            cond do
              entry.locked_until && DateTime.compare(entry.locked_until, now) == :gt ->
                [{subject, entry.locked_until, false}]

              entry.failures >= limit(kind) ->
                [{subject, start_lock(kind, entry, now), true}]

              true ->
                []
            end
          end)

        if locks == [] do
          Enum.each(entries, fn {_subject, entry} ->
            write_entry(entry,
              failures: entry.failures + 1,
              locks: entry.locks,
              window_start: entry.window_start
            )
          end)

          :ok
        else
          until = locks |> Enum.map(&elem(&1, 1)) |> Enum.max(DateTime)
          started = for {subject, until, true} <- locks, do: {subject, {:locked, until}}
          {:locked, minutes_left(until, now), started}
        end
      end)

    result
  end

  @doc """
  Settles a reserved attempt as failed. Returns for each subject `:counted`
  or `{:locked, until}` when this failure started a lock.
  """
  @spec settle_failure(scope(), [subject()], DateTime.t()) ::
          [{subject(), :counted | {:locked, DateTime.t()}}]
  def settle_failure(scope, subjects, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    {:ok, results} =
      Repo.transaction(fn ->
        Enum.map(subjects, fn {kind, _} = subject ->
          {_subject, entry} = locked_entry(scope, subject, now)

          if entry.failures >= limit(kind),
            do: {subject, {:locked, start_lock(kind, entry, now)}},
            else: {subject, :counted}
        end)
      end)

    results
  end

  @doc """
  Settles a reserved attempt as successful: the counter of the email
  address is cleared, the reservation on the IP address is given back.
  """
  @spec release(scope(), [subject()]) :: :ok
  def release(scope, subjects) do
    Enum.each(subjects, fn
      {:account, _} = subject ->
        clear(scope, subject)

      {:ip, _} = subject ->
        k = key(scope, subject)

        from(e in Entry, where: e.key == ^k and e.failures > 0)
        |> Repo.update_all(inc: [failures: -1])
    end)
  end

  @doc """
  Counts one failed attempt without a password check, for example a request
  of the "forgot password" form. Same result as `settle_failure/3`, or
  the locks it started when the attempt was refused.
  """
  @spec record_failure(scope(), [subject()], DateTime.t()) ::
          [{subject(), :counted | {:locked, DateTime.t()}}]
  def record_failure(scope, subjects, now \\ DateTime.utc_now()) do
    case reserve(scope, subjects, now) do
      :ok -> settle_failure(scope, subjects, now)
      {:locked, _minutes, started} -> started
    end
  end

  @doc "Clears the counter of an email address after a successful sign-in."
  @spec clear(scope(), subject()) :: :ok
  def clear(scope, subject) do
    k = key(scope, subject)

    {deleted, _} =
      from(e in Entry, where: e.key == ^k and is_nil(e.notified_at)) |> Repo.delete_all()

    if deleted == 0 do
      from(e in Entry, where: e.key == ^k and not is_nil(e.notified_at))
      |> Repo.update_all(
        set: [failures: 0, locks: 0, locked_until: nil, window_start: DateTime.utc_now(:second)]
      )
    end

    :ok
  end

  @doc """
  Remembers that the user was told about the lock of `subject`. Returns
  `true` if no notice was sent in the last hour, so at most one email per
  hour goes out even when the lock grows.
  """
  @spec claim_notice(scope(), subject(), DateTime.t()) :: boolean()
  def claim_notice(scope, subject, now \\ DateTime.utc_now()) do
    k = key(scope, subject)
    now = DateTime.truncate(now, :second)
    since = DateTime.add(now, -@account_max_lock, :minute)

    {count, _} =
      from(e in Entry,
        where: e.key == ^k and (is_nil(e.notified_at) or e.notified_at < ^since)
      )
      |> Repo.update_all(set: [notified_at: now])

    count == 1
  end

  # Counters that have been quiet for a day are not needed any more.
  defp purge(now) do
    before = DateTime.add(now, -1, :day)

    from(e in Entry,
      where: e.window_start < ^before and (is_nil(e.locked_until) or e.locked_until < ^before)
    )
    |> Repo.delete_all()
  end

  @doc "The hashed key, also used in log lines instead of the address."
  @spec key(scope(), subject()) :: String.t()
  def key(scope, {kind, value}) do
    normalized = value |> to_string() |> String.trim() |> String.downcase()

    :crypto.hash(:sha256, "#{scope}:#{kind}:#{normalized}")
    |> Base.encode16(case: :lower)
  end

  # The row of the subject, locked for this transaction and with a fresh
  # window when the old one is over. Rows are taken in a fixed order (email
  # address before IP address) so that two requests do not wait on each other.
  defp locked_entry(scope, subject, now) do
    k = key(scope, subject)
    Repo.insert!(%Entry{key: k, window_start: now}, on_conflict: :nothing, conflict_target: :key)
    entry = from(e in Entry, where: e.key == ^k, lock: "FOR UPDATE") |> Repo.one!()

    if window_over?(entry, now) do
      write_entry(entry, failures: 0, locks: 0, window_start: now, locked_until: nil)
      {subject, %{entry | failures: 0, locks: 0, window_start: now, locked_until: nil}}
    else
      {subject, entry}
    end
  end

  defp start_lock(kind, entry, now) do
    locks = entry.locks + 1
    until = DateTime.add(now, lock_minutes(kind, locks), :minute)
    write_entry(entry, failures: 0, locks: locks, window_start: now, locked_until: until)
    until
  end

  # Writes all fields, also those already changed in memory above.
  defp write_entry(entry, changes) do
    from(e in Entry, where: e.id == ^entry.id) |> Repo.update_all(set: changes)
  end

  # The window starts again 15 minutes after the first failure or after the
  # end of the last lock, whichever is later.
  defp window_over?(entry, now) do
    from = Enum.max([entry.window_start, entry.locked_until || entry.window_start], DateTime)
    DateTime.compare(now, DateTime.add(from, @window_minutes, :minute)) == :gt
  end

  defp limit(:account), do: @account_limit
  defp limit(:ip), do: @ip_limit

  defp lock_minutes(:account, locks),
    do: min(@account_first_lock * Integer.pow(2, locks - 1), @account_max_lock)

  defp lock_minutes(:ip, _locks), do: @ip_lock

  defp minutes_left(until, now), do: max(1, ceil(DateTime.diff(until, now) / 60))
end
