defmodule KeilaWeb.CampaignAttachmentController do
  @moduledoc """
  Download of a campaign's files for organisers (ADR 0005). Only reachable
  for users of the project; the files are never public.
  """
  use KeilaWeb, :controller

  alias Keila.Mailings
  alias Keila.Mailings.CampaignAttachments

  def show(conn, %{"id" => campaign_id, "attachment_id" => attachment_id}) do
    project = conn.assigns.current_project

    with %{} = campaign <- Mailings.get_project_campaign(project.id, campaign_id),
         %{} = attachment <- CampaignAttachments.get(campaign, attachment_id) do
      KeilaWeb.PrivateFile.send_download(conn, attachment)
    else
      _ -> raise KeilaWeb.NotFoundError
    end
  end
end
