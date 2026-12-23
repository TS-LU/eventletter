defmodule KeilaWeb.PublicCampaignController do
  use KeilaWeb, :controller

  plug :fetch_campaign

  @archive_csp "sandbox allow-popups allow-popups-to-escape-sandbox allow-top-navigation-by-user-activation; frame-ancestors *"

  def show(conn, _params) do
    # Eventletter: rendered without a contact, so nobody is greeted with the
    # name of the sample contact
    case Keila.Mailings.CampaignRenderer.render_preview(conn.assigns.campaign, nil) do
      %{valid?: true, html_body: html} when is_binary(html) ->
        # Eventletter: campaign files on the archive page (ADR 0005)
        campaign = conn.assigns.campaign
        html = KeilaWeb.ArchiveFiles.add_to_html(html, campaign)

        conn
        |> put_resp_header(
          "content-security-policy",
          KeilaWeb.ArchiveFiles.csp(@archive_csp, campaign)
        )
        |> put_resp_content_type("text/html")
        |> send_resp(200, html)

      %{valid?: true, text_body: text} when is_binary(text) ->
        # Eventletter: campaign files on the archive page (ADR 0005)
        text = KeilaWeb.ArchiveFiles.add_to_text(text, conn.assigns.campaign)
        conn |> put_resp_content_type("text/plain") |> send_resp(200, text)

      _ ->
        raise KeilaWeb.NotFoundError
    end
  end

  defp fetch_campaign(conn, _) do
    id = conn.params["id"]

    case Keila.Mailings.get_public_campaign(id) do
      nil -> raise KeilaWeb.NotFoundError
      campaign -> assign(conn, :campaign, campaign)
    end
  end
end
