defmodule Keila.Events.RetentionWorker do
  @moduledoc """
  Erases once a day the name, email address and guests of people who
  registered through the open registration, when the retention period of
  their project has passed since their last event (ADR 0032). Erases answers
  and guest names of everyone after the same period (ADR 0044).
  """
  use Oban.Worker, queue: :system, max_attempts: 1

  require Logger

  @impl Oban.Worker
  def perform(_job) do
    case Keila.Events.Registrations.erase_expired() do
      0 -> :ok
      count -> Logger.info("Retention: erased #{count} contacts of the open registration")
    end

    case Keila.Events.Answers.erase_expired() do
      0 -> :ok
      count -> Logger.info("Retention: erased the answers of #{count} participants")
    end

    :ok
  end
end
