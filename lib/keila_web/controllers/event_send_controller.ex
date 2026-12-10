defmodule KeilaWeb.EventSendController do
  @moduledoc """
  The check shown before invitations or updates are sent (ADR 0009, step 1).
  The sending itself stays in `KeilaWeb.EventController`, which runs the
  check again.
  """
  use KeilaWeb, :controller

  alias Keila.Events
  alias Keila.Events.SendCheck

  plug :fetch_event

  def new(conn, params) do
    kind = SendCheck.parse_kind(params["kind"])

    conn
    |> assign(:kind, kind)
    |> assign(:check, SendCheck.build(conn.assigns.event, kind))
    |> put_meta(:title, dgettext("eventletter", "Check before sending"))
    |> render("new.html")
  end

  defp fetch_event(conn, _opts) do
    case Events.get_project_event(conn.assigns.current_project.id, conn.path_params["id"]) do
      nil -> raise KeilaWeb.NotFoundError
      event -> assign(conn, :event, event)
    end
  end
end
