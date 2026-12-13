defmodule KeilaWeb.TableExportController do
  @moduledoc """
  Downloads of numbers as CSV or XLSX (ADR 0025). Items of other projects are
  never found. A project with exports switched off has none.
  """
  use KeilaWeb, :controller

  alias Keila.CampaignGroups
  alias Keila.CampaignStats
  alias Keila.Events
  alias Keila.Exports
  alias Keila.Exports.Reports
  alias Keila.Mailings
  alias Keila.Polls
  alias KeilaWeb.TableDownload

  plug :require_exports

  def campaign(conn, %{"id" => id} = params) do
    campaign = found(Mailings.get_project_campaign(project_id(conn), id))

    TableDownload.send_table(
      conn,
      params["format"],
      "email_#{campaign.id}",
      Reports.campaign(campaign)
    )
  end

  def event(conn, %{"id" => id} = params) do
    event = found(Events.get_project_event(project_id(conn), id))
    TableDownload.send_table(conn, params["format"], "event_#{event.id}", Reports.event(event))
  end

  def poll(conn, %{"id" => id} = params) do
    poll = found(Polls.get_project_poll(project_id(conn), id))
    TableDownload.send_table(conn, params["format"], "date-poll_#{poll.id}", Reports.poll(poll))
  end

  def dossier(conn, %{"id" => id} = params) do
    group = found(CampaignGroups.get_project_group(project_id(conn), id))

    TableDownload.send_table(
      conn,
      params["format"],
      "dossier_#{group.id}",
      Reports.dossier(group)
    )
  end

  def statistics(conn, params) do
    since = params["period"] |> CampaignStats.period() |> CampaignStats.since()
    campaigns = CampaignStats.project_campaigns(project_id(conn), since)
    TableDownload.send_table(conn, params["format"], "statistics", Reports.statistics(campaigns))
  end

  defp require_exports(conn, _opts) do
    if Exports.level(project_id(conn)) == :off, do: not_found(), else: conn
  end

  defp found(nil), do: not_found()
  defp found(item), do: item

  defp not_found, do: raise(KeilaWeb.NotFoundError)

  defp project_id(conn), do: conn.assigns.current_project.id
end
