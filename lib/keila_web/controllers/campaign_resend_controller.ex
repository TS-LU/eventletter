defmodule KeilaWeb.CampaignResendController do
  @moduledoc """
  "Send to more recipients" for a sent campaign: choose a segment or enter
  addresses, check who gets it, then send.
  """
  use KeilaWeb, :controller

  alias Keila.CampaignResends

  plug :authorize

  def show(conn, params) do
    campaign = conn.assigns.campaign
    selection = selection(params)
    preview? = params["preview"] == "true"
    preview = if preview?, do: CampaignResends.preview(campaign, selection)

    conn
    |> assign(:segments, Keila.Contacts.get_project_segments(campaign.project_id))
    |> assign(:segment_id, selection.segment_id || "")
    |> assign(:emails_text, params["emails"] || "")
    |> assign(:preview, preview)
    |> assign(
      :changed,
      if(preview?, do: CampaignResends.changed_addresses(campaign, preview.already), else: [])
    )
    |> assign(:allowed?, CampaignResends.allowed?(campaign))
    |> assign(:resends, CampaignResends.list(campaign))
    |> put_meta(:title, dgettext("eventletter", "Send to more recipients"))
    |> render("show.html")
  end

  def preview(conn, %{"edit_selection" => "true"} = params),
    do: show(conn, Map.delete(params, "preview"))

  def preview(conn, params), do: show(conn, Map.put(params, "preview", "true"))

  def create(conn, params) do
    campaign = conn.assigns.campaign
    project_id = campaign.project_id
    changed_ids = Map.get(params, "changed_contact_ids", [])
    actor = {:user, conn.assigns.current_user.id}

    case CampaignResends.send(campaign, selection(params), changed_ids, actor) do
      {:ok, resend} ->
        conn
        |> put_flash(
          :info,
          dngettext(
            "eventletter",
            "The campaign is being sent to %{count} more recipient.",
            "The campaign is being sent to %{count} more recipients.",
            resend.recipients_count
          )
        )
        |> redirect(to: Routes.campaign_path(conn, :stats, project_id, campaign.id))

      {:error, reason} ->
        conn
        |> put_flash(:error, KeilaWeb.CampaignResendView.error_message(reason))
        |> put_status(:unprocessable_entity)
        |> preview(params)
    end
  end

  defp selection(params) do
    %{
      segment_id: blank_to_nil(params["segment_id"]),
      emails: CampaignResends.parse_emails(params["emails"])
    }
  end

  defp blank_to_nil(value) when value in [nil, ""], do: nil
  defp blank_to_nil(value), do: value

  defp authorize(conn, _opts) do
    project = conn.assigns.current_project

    case Keila.Mailings.get_project_campaign(project.id, conn.path_params["id"]) do
      %{sent_at: sent_at} = campaign when not is_nil(sent_at) -> assign(conn, :campaign, campaign)
      _ -> raise KeilaWeb.NotFoundError
    end
  rescue
    Ecto.Query.CastError -> raise KeilaWeb.NotFoundError
  end
end
