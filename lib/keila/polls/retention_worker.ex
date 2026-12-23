defmodule Keila.Polls.RetentionWorker do
  @moduledoc """
  Deletes once a day the people and the answers of polls after the period that
  their project has set, see `Keila.Polls.Retention`.
  """
  use Oban.Worker, queue: :system, max_attempts: 1

  require Logger
  alias Keila.Polls.Retention

  @impl Oban.Worker
  def perform(_job) do
    case Retention.purge() do
      0 -> :ok
      count -> Logger.info("Retention: deleted the answers of #{count} polls")
    end

    case Retention.overdue_count() do
      0 -> :ok
      count -> Logger.error("Answers of #{count} polls are past their deletion date")
    end

    :ok
  end
end
