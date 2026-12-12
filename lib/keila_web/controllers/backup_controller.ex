defmodule KeilaWeb.BackupController do
  @moduledoc """
  The page "Backups" for instance administrators (ADR 0020). It only shows
  when the last backup ran; backups are made by `ops/backup.sh`.
  """
  use KeilaWeb, :controller

  plug :authorize

  def show(conn, _params) do
    conn
    |> assign(:status, Keila.Backups.status())
    |> assign(:stale_after_hours, Keila.Backups.stale_after_hours())
    |> put_meta(:title, dgettext("eventletter", "Backups"))
    |> render("show.html")
  end

  defp authorize(conn, _) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
