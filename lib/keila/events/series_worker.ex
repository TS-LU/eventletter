defmodule Keila.Events.SeriesWorker do
  @moduledoc """
  Daily job that creates the occurrences of all series up to their horizon,
  see `Keila.Events.Recurring.generate_all/0`.
  """
  use Oban.Worker, queue: :system, max_attempts: 3, unique: [period: 3600]

  @impl true
  def perform(_job) do
    Keila.Events.Recurring.generate_all()
    :ok
  end
end
