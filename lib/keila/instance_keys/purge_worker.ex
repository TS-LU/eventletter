defmodule Keila.InstanceKeys.PurgeWorker do
  @moduledoc "Removes entries of the history of instance keys after `ADMIN_API_LOG_DAYS`."

  use Oban.Worker, queue: :system, max_attempts: 1

  @impl true
  def perform(_job) do
    Keila.InstanceKeys.purge_events()
    :ok
  end
end
