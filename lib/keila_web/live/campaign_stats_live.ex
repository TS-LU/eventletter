defmodule KeilaWeb.CampaignStatsLive do
  use KeilaWeb, :live_view
  require Keila
  alias Keila.{Mailings, Tracking}

  @impl true
  def mount(_params, session, socket) do
    Gettext.put_locale(session["locale"])

    project = session["current_project"]
    campaign = session["campaign"]
    stats = Mailings.get_campaign_stats(campaign.id)
    link_sources = Keila.Tracking.PublicLinks.sources([campaign.id])
    link_stats = link_stats(campaign.id, link_sources)
    click_total = Tracking.get_click_total(campaign.id)
    waiting = Keila.Mailings.DeliveryRetry.waiting_count(campaign.id)
    account = session["account"]

    Keila.if_cloud do
      subscription = KeilaCloud.Billing.get_account_subscription(account.id)
    else
      subscription = nil
    end

    socket =
      socket
      |> assign(:campaign, campaign)
      |> assign(:current_project, project)
      |> assign(:stats, stats)
      |> assign(:chart_datasets, chart_datasets(stats))
      |> assign(:chart_labels, chart_labels(stats))
      |> assign(:link_sources, link_sources)
      |> assign(:link_stats, link_stats)
      |> assign(:click_total, click_total)
      |> assign(:waiting_count, waiting)
      |> assign(:account, account)
      |> assign(:subscription, subscription)
      |> put_default_assigns()
      |> schedule_update()

    {:ok, socket}
  end

  # Eventletter: targets filled in per recipient are counted together
  defp link_stats(campaign_id, sources) do
    static = Keila.Tracking.PublicLinks.static([campaign_id], sources)

    for {url, clicks} <- Tracking.get_link_stats(campaign_id, static),
        do: {url || dgettext("eventletter", "Personalised link targets"), clicks}
  end

  defp put_default_assigns(socket) do
    socket
  end

  @impl true
  def render(assigns) do
    Phoenix.View.render(KeilaWeb.CampaignView, "stats_live.html", assigns)
  end

  @impl true
  def handle_info(:update, socket) do
    stats = Mailings.get_campaign_stats(socket.assigns.campaign.id)
    link_stats = link_stats(socket.assigns.campaign.id, socket.assigns.link_sources)

    if stats.status != :sent, do: schedule_update(socket)

    socket =
      socket
      |> assign(:stats, stats)
      |> assign(:link_stats, link_stats)
      |> assign(:click_total, Tracking.get_click_total(socket.assigns.campaign.id))
      |> assign(
        :waiting_count,
        Keila.Mailings.DeliveryRetry.waiting_count(socket.assigns.campaign.id)
      )
      |> assign(:chart_datasets, chart_datasets(stats))
      |> assign(:chart_labels, chart_labels(stats))

    {:noreply, socket}
  end

  defp schedule_update(socket) do
    Process.send_after(self(), :update, 1000)
    socket
  end

  defp chart_datasets(stats) do
    [
      %{
        id: "opens",
        label: gettext("Opens"),
        data: stats[:opened_at_series] |> Enum.map(&elem(&1, 1))
      },
      %{
        id: "clicks",
        label: gettext("Clicks"),
        data: stats[:clicked_at_series] |> Enum.map(&elem(&1, 1))
      }
    ]
    |> Jason.encode!()
  end

  defp chart_labels(stats) do
    stats[:opened_at_series] |> Enum.map(&elem(&1, 0)) |> Jason.encode!()
  end
end
