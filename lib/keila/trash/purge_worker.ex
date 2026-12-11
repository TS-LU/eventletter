defmodule Keila.Trash.PurgeWorker do
  @moduledoc """
  Daily Oban cron job that deletes trash entries older than 30 days
  (ADR 0015).
  """
  use Oban.Worker,
    queue: :system,
    unique: [period: :infinity, states: [:available, :scheduled, :executing]]

  @impl true
  def perform(_job) do
    Keila.Trash.purge_expired()
    :ok
  end
end
