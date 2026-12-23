defmodule Keila.Backups do
  @moduledoc """
  Shows when the last backup ran (ADR 0020).

  The application does not make backups. The script `ops/backup.sh` runs
  outside of it, for example from cron, and writes a small status file after
  every run. This module only reads that file, so the application needs no
  access to the database dump or to the backup target. The encrypted copy for
  the download is a matter of `Keila.BackupDownload` (ADR 0024).

  The path of the file is set with the environment variable
  `BACKUP_STATUS_FILE`.
  """

  @stale_after_seconds 36 * 3600
  @max_message_length 300

  @type state :: :not_configured | :unknown | :ok | :stale | :failed

  @type status :: %{
          state: state(),
          finished_at: DateTime.t() | nil,
          database_bytes: non_neg_integer() | nil,
          uploads_bytes: non_neg_integer() | nil,
          download_copy: :off | :ok | :failed,
          message: String.t() | nil
        }

  @doc "Hours after which a backup counts as too old."
  @spec stale_after_hours() :: pos_integer()
  def stale_after_hours, do: div(@stale_after_seconds, 3600)

  @doc "Path of the status file or `nil` when it is not set."
  @spec status_file() :: String.t() | nil
  def status_file do
    case System.get_env("BACKUP_STATUS_FILE") do
      nil -> nil
      "" -> nil
      path -> path
    end
  end

  @doc """
  Reads the status file and classifies the last run.

  - `:not_configured`: `BACKUP_STATUS_FILE` is not set.
  - `:unknown`: the file is missing or cannot be read.
  - `:ok`: the last run succeeded and is not older than the limit.
  - `:stale`: the last run succeeded but is older than the limit.
  - `:failed`: the last run reported a failure.
  """
  @spec status(DateTime.t(), String.t() | nil) :: status()
  def status(now \\ DateTime.utc_now(), path \\ status_file())

  def status(_now, nil), do: empty(:not_configured)

  def status(now, path) do
    with {:ok, content} <- File.read(path),
         {:ok, %{} = data} <- Jason.decode(content) do
      classify(now, data)
    else
      _ -> empty(:unknown)
    end
  end

  defp classify(now, data) do
    finished_at = parse_time(data["finished_at"])

    state =
      cond do
        data["status"] == "failed" -> :failed
        data["status"] != "ok" -> :unknown
        is_nil(finished_at) -> :unknown
        DateTime.diff(now, finished_at) > @stale_after_seconds -> :stale
        true -> :ok
      end

    %{
      state: state,
      finished_at: finished_at,
      database_bytes: bytes(data["database_bytes"]),
      uploads_bytes: bytes(data["uploads_bytes"]),
      download_copy: download_copy(data["download_copy"]),
      message: message(data["message"])
    }
  end

  defp empty(state),
    do: %{
      state: state,
      finished_at: nil,
      database_bytes: nil,
      uploads_bytes: nil,
      download_copy: :off,
      message: nil
    }

  # What the script says about the encrypted copy for the download (ADR 0024).
  defp download_copy("ok"), do: :ok
  defp download_copy("failed"), do: :failed
  defp download_copy(_), do: :off

  defp parse_time(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> datetime
      _ -> nil
    end
  end

  defp parse_time(_), do: nil

  defp bytes(value) when is_integer(value) and value >= 0, do: value
  defp bytes(_), do: nil

  defp message(value) when is_binary(value) and value != "",
    do: String.slice(value, 0, @max_message_length)

  defp message(_), do: nil
end
