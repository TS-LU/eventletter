defmodule KeilaWeb.ApiCampaignCloneController do
  @moduledoc """
  `POST /api/v1/campaigns/:id/actions/clone` (ADR 0010): copies a campaign
  with its PDF files, like "Clone" in the web interface. The body may set
  `subject`, `segment_id` and `sender_id` for the copy.
  """
  use KeilaWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias Keila.Mailings
  alias KeilaWeb.Api.{Errors, Schemas}

  plug KeilaWeb.Api.Plugs.Authorization
  plug KeilaWeb.Api.Plugs.Normalization

  tags(["Campaign"])

  operation(:create,
    summary: "Clone Campaign",
    description: """
    Creates a draft copy of the campaign, including its attached PDF files.
    `subject`, `segment_id` and `sender_id` can be changed for the copy, for
    example to send the same campaign again to one contact.
    """,
    parameters: [id: [in: :path, type: :string, description: "Campaign ID"]],
    request_body:
      {"Clone params", "application/json", Schemas.MailingsCampaign.CloneParams, required: false},
    responses: [
      ok: {"Campaign response", "application/json", Schemas.MailingsCampaign.Response}
    ]
  )

  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, %{id: id}) do
    case Mailings.get_project_campaign(project_id(conn), id) do
      %Mailings.Campaign{} = campaign ->
        case Mailings.clone_campaign(campaign.id, clone_params(conn)) do
          {:ok, copy} ->
            conn
            |> put_view(KeilaWeb.ApiCampaignView)
            |> render("campaign.json", %{campaign: copy})

          {:error, changeset} ->
            Errors.send_changeset_error(conn, changeset)
        end

      nil ->
        Errors.send_404(conn)
    end
  end

  defp clone_params(conn) do
    data =
      case conn.body_params do
        %{data: %{} = data} -> data
        _ -> %{}
      end

    data
    |> Map.take([:subject, :segment_id, :sender_id])
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
  end

  defp project_id(conn), do: conn.assigns.current_project.id
end
