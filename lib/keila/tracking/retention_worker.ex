defmodule Keila.Tracking.RetentionWorker do
  @moduledoc """
  Daily Oban cron job that reduces old opens and clicks to sums (Eventletter).
  """
  use Oban.Worker,
    queue: :system,
    unique: [period: :infinity, states: [:available, :scheduled, :executing]]

  @impl true
  def perform(_job), do: Keila.Tracking.Retention.run()
end
