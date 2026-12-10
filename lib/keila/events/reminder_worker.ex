defmodule Keila.Events.ReminderWorker do
  @moduledoc """
  Periodic job (every 15 minutes) that writes due event reminders into the
  outbox, see `Keila.Events.Reminders.run/1`.
  """
  use Oban.Worker, queue: :system, max_attempts: 1, unique: [period: 600]

  @impl true
  def perform(_job) do
    Keila.Events.Reminders.run()
    :ok
  end
end
