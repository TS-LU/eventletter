defmodule Keila.BackupDownload do
  @moduledoc """
  Hands out the encrypted copy of the latest backup (ADR 0024).

  The backup script `ops/backup.sh` encrypts the copy with `age` and puts it
  into a folder that the application can read but not change. The server only
  has the public key, so the application cannot read what the file holds. This
  module finds the copy, limits the downloads and keeps a log of them.

  The folder is set with the environment variable `BACKUP_DOWNLOAD_DIR`.
  """
  use Keila.Repo

  alias Keila.BackupDownload.LogEntry

  @hourly_limit 3
  @keep_months 12
  @file_name ~r/\Aeventletter-backup-\d{4}-\d{2}-\d{2}-\d{6}(-\d+)?\.tar\.age\z/
  @age_header "age-encryption.org/v1\n"

  @type copy :: %{
          name: String.t(),
          path: String.t(),
          size: non_neg_integer(),
          made_at: DateTime.t()
        }

  @doc "Downloads of the whole instance that are possible within one hour."
  @spec hourly_limit() :: pos_integer()
  def hourly_limit, do: @hourly_limit

  @doc "Months after which entries of the log are deleted."
  @spec keep_months() :: pos_integer()
  def keep_months, do: @keep_months

  @doc "The folder of the copy or `nil` when it is not set."
  @spec dir() :: String.t() | nil
  def dir do
    case System.get_env("BACKUP_DOWNLOAD_DIR") do
      nil -> nil
      "" -> nil
      path -> path
    end
  end

  @doc """
  The newest copy in the folder.

  Only a regular file that carries the name of the script and starts like an
  `age` file counts, so nothing unencrypted is ever handed out.
  `:not_configured` means that there is no folder, `:none` that it holds no
  copy.
  """
  @spec find_copy(String.t() | nil) :: {:ok, copy()} | :none | :not_configured
  def find_copy(dir \\ dir())

  def find_copy(nil), do: :not_configured

  def find_copy(dir) do
    case File.ls(dir) do
      {:ok, names} ->
        names
        |> Enum.filter(&(&1 =~ @file_name))
        |> Enum.flat_map(&read_copy(dir, &1))
        |> Enum.max_by(&{DateTime.to_unix(&1.made_at), &1.name}, fn -> nil end)
        |> case do
          nil -> :none
          copy -> {:ok, copy}
        end

      {:error, _} ->
        :not_configured
    end
  end

  defp read_copy(dir, name) do
    path = Path.join(dir, name)

    with {:ok, %File.Stat{type: :regular, size: size, mtime: mtime}} <-
           File.lstat(path, time: :posix),
         {:ok, @age_header} <-
           File.open(path, [:read, :binary], &IO.binread(&1, byte_size(@age_header))) do
      [%{name: name, path: path, size: size, made_at: DateTime.from_unix!(mtime)}]
    else
      _ -> []
    end
  end

  @doc "True when no further download is possible at the moment."
  @spec limit_reached?(DateTime.t()) :: boolean()
  def limit_reached?(now \\ DateTime.utc_now()) do
    since = DateTime.add(now, -3600)

    from(e in LogEntry, where: e.result == "downloaded" and e.inserted_at > ^since)
    |> Repo.aggregate(:count) >= @hourly_limit
  end

  @doc """
  Allows one download, writes it down and queues the email to the
  administrators, or refuses because of the limit.
  """
  @spec register(Keila.Auth.User.t(), DateTime.t()) :: :ok | {:error, :limit}
  def register(user, now \\ DateTime.utc_now()) do
    {:ok, result} =
      Repo.transaction(fn ->
        # Two requests at the same time must not both take the last place.
        Repo.query!("SELECT pg_advisory_xact_lock(hashtext('eventletter.backup_download'))")

        if limit_reached?(now) do
          log(user, "limited", now)
          {:error, :limit}
        else
          log(user, "downloaded", now)
          tell_administrators(user, now)
          :ok
        end
      end)

    result
  end

  @doc "Writes down an attempt with a wrong password or code."
  @spec log_refused(Keila.Auth.User.t(), DateTime.t()) :: :ok
  def log_refused(user, now \\ DateTime.utc_now()), do: log(user, "refused", now)

  @doc """
  The latest entries of the log, newest first, at most `limit`.

  Three places are kept for refused attempts and the others for downloads, so
  that neither pushes the other off the page.
  """
  @spec recent(pos_integer()) :: [LogEntry.t()]
  def recent(limit \\ 10) do
    downloads = latest_ids(["downloaded"], limit)
    refusals = latest_ids(["refused", "limited"], limit)
    kept = min(length(refusals), max(3, limit - length(downloads)))
    ids = Enum.take(downloads, limit - kept) ++ Enum.take(refusals, kept)

    # The database sorts: in Elixir the ids are texts without an order.
    from(e in LogEntry, where: e.id in ^ids, order_by: [desc: e.inserted_at, desc: e.id])
    |> Repo.all()
  end

  defp latest_ids(results, limit) do
    from(e in LogEntry,
      where: e.result in ^results,
      order_by: [desc: e.inserted_at, desc: e.id],
      limit: ^limit,
      select: e.id
    )
    |> Repo.all()
  end

  @doc "Deletes entries older than `keep_months/0`."
  @spec purge(DateTime.t()) :: non_neg_integer()
  def purge(now \\ DateTime.utc_now()) do
    before = DateTime.shift(now, month: -@keep_months)
    {count, _} = from(e in LogEntry, where: e.inserted_at < ^before) |> Repo.delete_all()
    count
  end

  defp log(user, result, now) do
    Repo.insert!(%LogEntry{
      user_id: user.id,
      user_email: user.email,
      result: result,
      inserted_at: now
    })

    :ok
  end

  defp tell_administrators(user, now) do
    for admin_id <- Keila.Operations.Sending.administrator_ids() do
      Keila.Operations.NoticeWorker.new(%{
        "user_id" => admin_id,
        "kind" => "backup_downloaded",
        "by" => user.email,
        "at" => now |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      })
      |> Repo.insert!()
    end
  end
end
