defmodule Keila.Bounces.Worker do
  @moduledoc """
  Reads the bounce mailbox every ten minutes, if one is configured
  (`Keila.Bounces`). Logs counts and error names only.
  """
  use Oban.Worker,
    queue: :system,
    max_attempts: 1,
    unique: [period: :infinity, states: [:available, :scheduled, :executing]]

  require Logger

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(_job) do
    if Keila.Demo.enabled?() do
      :ok
    else
      case Keila.Bounces.check() do
        {:ok, 0} ->
          :ok

        {:ok, count} ->
          Logger.info("Bounce mailbox: #{count} emails marked as bounced")

        {:error, reason} ->
          Logger.warning("Bounce mailbox could not be read: #{inspect(reason)}")
          {:cancel, :bounce_mailbox_unavailable}
      end
    end
  end
end
