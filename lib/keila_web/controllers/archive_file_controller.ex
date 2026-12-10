defmodule KeilaWeb.ArchiveFileController do
  @moduledoc """
  Download of a campaign file from the public archive (ADR 0005, amendment).
  Answers 404 unless the campaign is public and sent, allows downloads in the
  archive, and the token matches the file.
  """
  use KeilaWeb, :controller

  alias Keila.Mailings.CampaignAttachments

  def show(conn, %{"id" => campaign_id, "attachment_id" => attachment_id, "token" => token}) do
    with %{} = campaign <- Keila.Mailings.get_public_campaign(campaign_id),
         %{} = attachment <- CampaignAttachments.get_for_archive(campaign, attachment_id, token) do
      KeilaWeb.PrivateFile.send_download(conn, attachment)
    else
      _ -> raise KeilaWeb.NotFoundError
    end
  end
end
