defmodule Keila.BackupDownload.PurgeWorker do
  @moduledoc "Removes entries of the download log of the backup after twelve months."

  use Oban.Worker, queue: :system, max_attempts: 1

  @impl true
  def perform(_job) do
    Keila.BackupDownload.purge()
    :ok
  end
end
