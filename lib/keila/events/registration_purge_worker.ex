defmodule Keila.Events.RegistrationPurgeWorker do
  @moduledoc """
  Removes expired registrations of all projects and the counted emails that
  are older than the longest limit (ADR 0031).
  """
  use Oban.Worker, queue: :system, max_attempts: 1

  @impl Oban.Worker
  def perform(_job) do
    Keila.Events.Registrations.purge()
    :ok
  end
end
