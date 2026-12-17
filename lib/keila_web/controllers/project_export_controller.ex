defmodule KeilaWeb.ProjectExportController do
  @moduledoc """
  Download of the data of a project as a ZIP file (ADR 0020). Only for
  administrators, because the file holds personal data.
  """
  use KeilaWeb, :controller

  require Logger

  plug :authorize

  def show(conn, params) do
    project = conn.assigns.current_project
    back = Routes.project_settings_path(conn, :show, project.id, "general")

    KeilaWeb.ListExport.run(conn, params, back, "project_zip", nil, fn conn ->
      send_zip(conn, project, back)
    end)
  end

  defp send_zip(conn, project, back) do
    sent =
      Keila.ProjectExport.with_file(project, DateTime.utc_now(), fn filename, path ->
        # Only the project id is logged, never any content.
        Logger.info("Project export created for #{project.id}")

        conn
        |> put_resp_content_type("application/zip")
        |> put_resp_header("content-disposition", ~s(attachment; filename="#{filename}"))
        |> put_resp_header("cache-control", "no-store")
        |> send_file(200, path)
      end)

    case sent do
      %Plug.Conn{} ->
        sent

      {:error, _reason} ->
        conn
        |> put_flash(:error, dgettext("eventletter", "The export could not be created."))
        |> redirect(to: back)
    end
  end

  defp authorize(conn, _) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
