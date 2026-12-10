defmodule KeilaWeb.EventEmailController do
  @moduledoc """
  Preview and test email of event emails (ADR 0009, step 1).
  """
  use KeilaWeb, :controller

  alias Keila.Events
  alias Keila.Events.EmailPreview
  alias KeilaWeb.EventView

  plug :fetch_event

  def show(conn, params) do
    event = conn.assigns.event
    kind = EmailPreview.parse_kind(params["kind"])
    width = if params["width"] == "phone", do: :phone, else: :desktop

    conn
    |> assign(:kind, kind)
    |> assign(:width, width)
    |> assign(:preview, EmailPreview.render(event, kind))
    |> put_meta(:title, dgettext("eventletter", "Email preview"))
    |> render("show.html")
  end

  def test(conn, params) do
    event = conn.assigns.event
    kind = EmailPreview.parse_kind(params["kind"])
    email = conn.assigns.current_user.email
    back = Routes.event_email_path(conn, :show, event.project_id, event.id, kind: kind)

    case EmailPreview.send_test(event, kind, email) do
      :ok ->
        conn
        |> put_flash(
          :info,
          dgettext("eventletter", "A test email is being sent to %{email}.", email: email)
        )
        |> redirect(to: back)

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: back)
    end
  end

  defp fetch_event(conn, _opts) do
    case Events.get_project_event(conn.assigns.current_project.id, conn.path_params["id"]) do
      nil -> raise KeilaWeb.NotFoundError
      event -> assign(conn, :event, event)
    end
  end
end
