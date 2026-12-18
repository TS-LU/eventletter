defmodule Keila.Mailings.DeliverScheduledCampaignsWorker do
  # Eventletter: runs every minute; in maintenance they must not pile up
  use Oban.Worker,
    queue: :campaign_scheduler,
    unique: [period: :infinity, states: :incomplete]

  alias Keila.Mailings

  def perform(%Oban.Job{}) do
    # Eventletter: nothing while sending is held, and newsletters that were due
    # during a hold wait for a person (ADR 0036)
    with false <- Keila.Operations.Maintenance.enabled?(),
         %{held: false} = state <- Keila.Operations.Sending.state() do
      Mailings.get_campaigns_to_be_delivered(DateTime.utc_now())
      |> Enum.reject(&Keila.Operations.Sending.missed?(&1, state))
      |> Enum.each(fn c ->
        Mailings.deliver_campaign_async(c.id)
      end)
    end

    :ok
  end
end
