defmodule KeilaWeb.MaintenanceController do
  @moduledoc """
  The page on which an instance administrator ends the maintenance (ADR 0036).
  Opening it changes nothing.
  """
  use KeilaWeb, :controller
  alias Keila.InstanceKeys
  alias Keila.Operations.Maintenance

  plug :authorize

  def show(conn, _params) do
    conn
    |> assign(:state, Maintenance.state())
    |> put_meta(:title, dgettext("eventletter", "Maintenance"))
    |> render("show.html")
  end

  def disable(conn, _params) do
    conn =
      case Maintenance.disable() do
        {:ok, _} ->
          InstanceKeys.log(nil, "maintenance_off")
          put_flash(conn, :info, dgettext("eventletter", "Maintenance ended"))

        _ ->
          conn
      end

    redirect(conn, to: ~p"/admin/maintenance")
  end

  defp authorize(conn, _) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
