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
      changes_form_emails?(conn, action) -> "send"
      action == {KeilaWeb.ApiMessageController, :render} -> "read"
      conn.method in ["GET", "HEAD"] -> "read"
      true -> "write"
    end
  end

  # What is scheduled goes out as it then is, so changing it is part of sending.
  @used_by %{
    {KeilaWeb.ApiCampaignController, :update} => :id,
    {KeilaWeb.ApiSegmentController, :update} => :segment_id,
    {KeilaWeb.ApiSegmentController, :delete} => :segment_id
  }

  @template_changes [
    {KeilaWeb.ApiTemplateController, :update},
    {KeilaWeb.ApiTemplateController, :delete}
  ]

  # A layout is also used by published events and by polls.
  defp changes_what_is_scheduled?(conn, action) when action in @template_changes do
    case conn.path_params do
      %{"id" => id} ->
        KeilaWeb.EventletterPermissions.template_in_use?(conn.assigns.current_project.id, id)

      _ ->
        false
    end
  end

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

  # A form sends its emails to whoever signs up, so what they say and whether
  # they are sent is part of sending.
  defp changes_form_emails?(conn, {KeilaWeb.ApiFormController, action})
       when action in [:create, :update] do
    data = conn.params["data"]
    data = if is_map(data), do: data, else: %{}
    settings = if is_map(data["settings"]), do: data["settings"], else: %{}

    Map.has_key?(data, "welcome_email") or Map.has_key?(data, "double_opt_in_email") or
      Enum.any?(
        ["welcome_enabled", "double_opt_in_required"],
        &(settings[&1] in [true, "true"])
      ) or
      (action == :update and Map.has_key?(data, "sender_id"))
  end

  defp changes_form_emails?(_conn, _action), do: false

  # A change can give places to people who wait, and they get an email.
  defp may_move_up_waiting_list?(conn, {KeilaWeb.ApiEventController, :update}) do
    with %{"id" => id} <- conn.path_params,
         %{} = event <- Keila.Events.get_project_event(conn.assigns.current_project.id, id) do
      Keila.Events.someone_may_move_up?(event)
    else
      _ -> false
    end
  end

  defp may_move_up_waiting_list?(_conn, _action), do: false
end
