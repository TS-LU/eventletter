defmodule Keila.BackupDownload.LogEntry do
  @moduledoc """
  One line of the download log of the backup (ADR 0024): which account, when,
  and with which result.
  """
  use Keila.Schema

  schema "backup_download_log" do
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:user_email, :string)
    field(:result, :string)

    timestamps(updated_at: false, type: :utc_datetime_usec)
  end
end
