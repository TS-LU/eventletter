defmodule KeilaWeb.ArchiveController do
  @moduledoc """
  Downloads of the archive PDF (ADR 0026). Items of other projects are never
  found. A project with exports switched off has none. The file is made for
  the download and not stored.
  """
  use KeilaWeb, :controller

  require Logger

  alias Keila.Archive
  alias Keila.CampaignGroups
  alias Keila.Events
  alias Keila.Exports
  alias Keila.Mailings
  alias Keila.Polls
  alias KeilaWeb.TableDownload

  plug :require_exports

  def campaign(conn, %{"id" => id}) do
    campaign = found(Mailings.get_project_campaign(project_id(conn), id))
    back = Routes.campaign_path(conn, :stats, project_id(conn), campaign.id)
    deliver(conn, :email, campaign, "email_#{campaign.id}", back)
  end

  def event(conn, %{"id" => id}) do
    event = found(Events.get_project_event(project_id(conn), id))
    back = Routes.event_path(conn, :show, project_id(conn), event.id)
    deliver(conn, :event, event, "event_#{event.id}", back)
  end

  def poll(conn, %{"id" => id}) do
    poll = found(Polls.get_project_poll(project_id(conn), id))
    back = Routes.poll_path(conn, :show, project_id(conn), poll.id)
    deliver(conn, :poll, poll, "date-poll_#{poll.id}", back)
  end

  def dossier(conn, %{"id" => id}) do
    group = found(CampaignGroups.get_project_group(project_id(conn), id))
    back = Routes.campaign_group_path(conn, :show, project_id(conn), group.id)
    deliver(conn, :dossier, group, "dossier_#{group.id}", back)
  end

  defp deliver(conn, kind, item, name, back) do
    document = Archive.Documents.build(kind, item, project: conn.assigns.current_project)

    case Archive.pdf(document) do
      {:ok, pdf} ->
        TableDownload.send_download(conn, "application/pdf", name, "pdf", pdf)

      {:error, reason} ->
        Logger.error("The archive PDF #{name} could not be made: #{reason}")

        conn
        |> put_flash(:error, message(reason))
        |> redirect(to: back)
    end
  end

  defp message(:attachments_too_large) do
    dgettext(
      "eventletter",
      "The attached files together are larger than %{size} MB, too much for one PDF. Download the emails and events one by one.",
      size: div(Archive.max_attachment_bytes(), 1_000_000)
    )
  end

  defp message(:too_many_pages) do
    dgettext(
      "eventletter",
      "The attached files together have more than %{count} pages, too much for one PDF. Download the emails and events one by one.",
      count: Archive.max_attachment_pages()
    )
  end

  defp message(_reason), do: dgettext("eventletter", "The PDF could not be made.")

  defp require_exports(conn, _opts) do
    if Exports.level(project_id(conn)) == :off, do: not_found(), else: conn
  end

  defp found(nil), do: not_found()
  defp found(item), do: item

  defp not_found, do: raise(KeilaWeb.NotFoundError)

  defp project_id(conn), do: conn.assigns.current_project.id
end
