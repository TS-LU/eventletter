defmodule KeilaWeb.CampaignSendGuard do
  @moduledoc """
  Keeps the campaign editor to the role of its user (ADR 0028). The router
  decides who opens the editor; what comes over the open connection is decided
  here, from the role as it is at that moment.

  Without `:manage` nothing is sent or scheduled. A campaign that is already
  scheduled or sent is then not changed at all.
  """
  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [attach_hook: 4]
  alias Keila.Roles

  @sending ["review", "send", "schedule", "unschedule"]
  # What leaves a campaign as it is.
  @harmless ["send-preview", "dismiss-preview-error"]

  @doc "Assigns `:may_send` and watches the events of the editor."
  def attach(socket, session) do
    socket =
      socket
      |> assign(:user_id, session["user_id"])

    socket
    |> assign(:may_send, Roles.allows?(role(socket), :manage))
    |> attach_hook(:eventletter_roles, :handle_event, &guard/3)
  end

  @doc "Whether the user may change the campaign of the editor now."
  def may_change?(socket) do
    role = role(socket)

    Roles.allows?(role, :manage) or
      (Roles.allows?(role, :edit) and not on_its_way?(socket.assigns.campaign.id))
  end

  defp guard(event, _params, socket) do
    role = role(socket)

    allowed? =
      cond do
        Roles.allows?(role, :manage) -> true
        event in @sending -> false
        not Roles.allows?(role, :edit) -> false
        event in @harmless -> true
        true -> not on_its_way?(socket.assigns.campaign.id)
      end

    if allowed?, do: {:cont, socket}, else: {:halt, socket}
  end

  # `nil`, which allows nothing, for somebody who is no member any more.
  defp role(socket) do
    %{user_id: user_id, current_project: project} = socket.assigns

    if user_id && Keila.Projects.get_user_project(user_id, project.id),
      do: Roles.role(project.id, user_id)
  end

  # Read again, somebody else may have scheduled it meanwhile.
  defp on_its_way?(campaign_id) do
    case Keila.Mailings.get_campaign(campaign_id) do
      %{sent_at: nil, scheduled_for: nil} -> false
      _ -> true
    end
  end
end
