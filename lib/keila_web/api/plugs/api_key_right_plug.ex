defmodule KeilaWeb.Api.Plugs.KeyRight do
  @moduledoc """
  Which right of an API key a request needs (ADR 0034).

  Reading needs `read` and everything else `write`. Whatever sends an email
  needs `send`, and so does changing a campaign that is scheduled or being
  sent, or the segment or layout it uses, and changing an event whose waiting list may move up.
  Rendering a message sends nothing and needs only `read`.
  """

  import Ecto.Query
  alias Keila.Auth.ApiKeyRights
  alias Keila.Mailings.Campaign

  @sending [
    {KeilaWeb.ApiCampaignController, :deliver},
    {KeilaWeb.ApiCampaignController, :schedule},
    {KeilaWeb.ApiMessageController, :create},
    # sends the confirmation or welcome email of the form
    {KeilaWeb.ApiFormController, :submit}
  ]

  @doc "Returns `:ok`, or the right that the key of `token` lacks."
  @spec check(Plug.Conn.t(), Keila.Auth.Token.t()) :: :ok | {:missing_right, String.t()}
  def check(conn, token) do
    right = required(conn)
    if right in ApiKeyRights.of(token), do: :ok, else: {:missing_right, right}
  end

  defp required(conn) do
    action = {Phoenix.Controller.controller_module(conn), Phoenix.Controller.action_name(conn)}

    cond do
      action in @sending -> "send"
      changes_what_is_scheduled?(conn, action) -> "send"
      may_move_up_waiting_list?(conn, action) -> "send"
      action == {KeilaWeb.ApiMessageController, :render} -> "read"
      conn.method in ["GET", "HEAD"] -> "read"
      true -> "write"
    end
  end

  # What is scheduled goes out as it then is, so changing it is part of sending.
  @used_by %{
    {KeilaWeb.ApiCampaignController, :update} => :id,
    {KeilaWeb.ApiSegmentController, :update} => :segment_id,
    {KeilaWeb.ApiSegmentController, :delete} => :segment_id,
    {KeilaWeb.ApiTemplateController, :update} => :template_id,
    {KeilaWeb.ApiTemplateController, :delete} => :template_id
  }

  defp changes_what_is_scheduled?(conn, action) do
    with field when not is_nil(field) <- @used_by[action],
         %{"id" => id} <- conn.path_params do
      project_id = conn.assigns.current_project.id

      Campaign
      |> where([c], c.project_id == ^project_id and field(c, ^field) == ^id)
      |> where(
        [c],
        (not is_nil(c.scheduled_for) and is_nil(c.sent_at)) or c.id in subquery(being_rendered())
      )
      |> Keila.Repo.exists?()
    else
      _ -> false
    end
  end

  # Sending has started, but emails of the campaign are still to be written.
  defp being_rendered do
    Keila.Mailings.Message
    |> where([m], m.status == :unrendered and not is_nil(m.campaign_id))
    |> select([m], m.campaign_id)
  end

  # A change can give places to people who wait, and they get an email.
  defp may_move_up_waiting_list?(conn, {KeilaWeb.ApiEventController, :update}) do
    with %{"id" => id} <- conn.path_params,
         %{state: :published} = event <-
           Keila.Events.get_project_event(conn.assigns.current_project.id, id) do
      Keila.Events.Participant
      |> where([p], p.event_id == ^event.id)
      |> where([p], p.state == :waitlisted and not is_nil(p.contact_id))
      |> Keila.Repo.exists?()
    else
      _ -> false
    end
  end

  defp may_move_up_waiting_list?(_conn, _action), do: false
end
