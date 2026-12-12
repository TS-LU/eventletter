defmodule KeilaWeb.ProjectExportController do
  @moduledoc """
  Download of the data of a project as a ZIP file (ADR 0020). Only for
  administrators, because the file holds personal data.
  """
  use KeilaWeb, :controller

  require Logger

  plug :authorize

  def show(conn, _params) do
    project = conn.assigns.current_project

    case Keila.ProjectExport.build(project) do
      {:ok, {filename, binary}} ->
        # Only the project id is logged, never any content.
        Logger.info("Project export created for #{project.id}")

        conn
        |> put_resp_content_type("application/zip")
        |> put_resp_header("content-disposition", ~s(attachment; filename="#{filename}"))
        |> put_resp_header("cache-control", "no-store")
        |> send_resp(200, binary)

      {:error, _reason} ->
        conn
        |> put_flash(:error, dgettext("eventletter", "The export could not be created."))
        |> redirect(to: Routes.project_settings_path(conn, :show, project.id, "general"))
    end
  end

  defp authorize(conn, _) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
