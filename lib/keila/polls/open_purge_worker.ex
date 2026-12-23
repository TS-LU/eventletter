defmodule Keila.Polls.OpenPurgeWorker do
  @moduledoc """
  Hourly job that deletes the answers of open date polls after their time.
  It also runs while open polls are switched off.
  """
  use Oban.Worker, queue: :system, max_attempts: 1

  require Logger
  alias Keila.Polls.Open

  @impl Oban.Worker
  def perform(_job) do
    Open.purge()

    case Open.overdue_count() do
      0 -> :ok
      count -> Logger.error("Answers of #{count} open polls are past their deletion date")
    end

    :ok
  end
end
