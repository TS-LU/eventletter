defmodule KeilaWeb.SendingHoldController do
  @moduledoc """
  The page on which an instance administrator releases held sending (ADR 0036).
  Opening it changes nothing.
  """
  use KeilaWeb, :controller
  alias Keila.InstanceKeys
  alias Keila.Operations.Sending

  plug :authorize

  def show(conn, _params) do
    state = Sending.state()

    conn
    |> assign(:state, state)
    |> assign(:due, Sending.due_count(state))
    |> put_meta(:title, dgettext("eventletter", "Release sending"))
    |> render("show.html")
  end

  def release(conn, params) do
    choice =
      Enum.find(Sending.on_resume_choices(), &(Atom.to_string(&1) == params["on_resume"]))

    case choice && Sending.release(choice) do
      {:ok, _state} ->
        InstanceKeys.log(nil, "sending_released", params["on_resume"])

        conn
        |> put_flash(:info, dgettext("eventletter", "Sending is released"))
        |> redirect(to: ~p"/admin/sending")

      _ ->
        redirect(conn, to: ~p"/admin/sending")
    end
  end

  defp authorize(conn, _) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
