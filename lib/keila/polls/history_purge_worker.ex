defmodule Keila.Polls.HistoryPurgeWorker do
  @moduledoc "Removes entries of the history of polls after twelve months."

  use Oban.Worker, queue: :system, max_attempts: 1

  @impl true
  def perform(_job) do
    Keila.Polls.History.purge()
    :ok
  end
end
