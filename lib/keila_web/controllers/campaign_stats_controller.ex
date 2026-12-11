defmodule KeilaWeb.CampaignStatsController do
  @moduledoc """
  Campaign statistics over a whole project and, for administrators, over the
  whole instance (ADR 0016). Only numbers, never people.
  """
  use KeilaWeb, :controller

  alias Keila.CampaignStats

  plug :require_admin when action in [:instance]

  def project(conn, params) do
    period = CampaignStats.period(params["period"])
    since = CampaignStats.since(period)

    rows =
      conn.assigns.current_project.id
      |> CampaignStats.project_campaigns(since)
      |> CampaignStats.rows()

    conn
    |> assign(:period, period)
    |> assign(:rows, rows)
    |> assign(:summary, CampaignStats.summary(rows))
    |> assign(:months, CampaignStats.by_month(rows))
    |> put_meta(:title, dgettext("eventletter", "Campaign statistics"))
    |> render("project.html")
  end

  def instance(conn, params) do
    period = CampaignStats.period(params["period"])

    conn
    |> assign(:period, period)
    |> assign(:projects, CampaignStats.instance(CampaignStats.since(period)))
    |> put_meta(:title, dgettext("eventletter", "Campaign statistics of all projects"))
    |> render("instance.html")
  end

  defp require_admin(conn, _opts) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
