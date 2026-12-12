defmodule KeilaWeb.ProjectSettingsController do
  @moduledoc """
  Settings of a project in tabs (ADR 0019). The name and deleting stay with
  Keila's page; theme, senders and reminders have their own pages and are
  linked.
  """
  use KeilaWeb, :controller

  alias Keila.ProjectSettings

  @tabs ~w(general texts sending appointments)

  @doc "The tabs in the order they are shown."
  @spec tabs() :: [String.t()]
  def tabs, do: @tabs

  def index(conn, _params),
    do:
      redirect(conn,
        to: Routes.project_settings_path(conn, :show, current_project(conn).id, "general")
      )

  def show(conn, %{"tab" => tab}) when tab in @tabs do
    settings = ProjectSettings.get_or_new(current_project(conn).id)
    render_tab(conn, tab, ProjectSettings.change(settings))
  end

  def show(conn, _params), do: index(conn, %{})

  def update(conn, %{"tab" => "texts", "settings" => params}) do
    project = current_project(conn)

    case ProjectSettings.update(
           project.id,
           Map.take(params, ["language", "signature", "footer_text"])
         ) do
      {:ok, _settings} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Settings saved."))
        |> redirect(to: Routes.project_settings_path(conn, :show, project.id, "texts"))

      {:error, changeset} ->
        conn |> put_status(400) |> render_tab("texts", changeset)
    end
  end

  def update(conn, %{"tab" => "sending", "settings" => params}) do
    save(conn, "sending", Map.take(params, ["default_sender_id", "default_template_id"]))
  end

  def update(conn, %{"tab" => "appointments", "settings" => params}) do
    save(conn, "appointments", Map.take(params, ["time_zone", "appointment_language"]))
  end

  def update(conn, _params), do: index(conn, %{})

  defp save(conn, tab, params) do
    project = current_project(conn)

    case ProjectSettings.update(project.id, params) do
      {:ok, _settings} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Settings saved."))
        |> redirect(to: Routes.project_settings_path(conn, :show, project.id, tab))

      {:error, changeset} ->
        conn |> put_status(400) |> render_tab(tab, changeset)
    end
  end

  defp render_tab(conn, tab, changeset) do
    project = current_project(conn)

    conn
    |> assign(:senders, Keila.Mailings.get_project_senders(project.id))
    |> assign(:templates, Keila.Templates.get_project_templates(project.id))
    |> assign(:tab, tab)
    |> assign(:changeset, changeset)
    |> put_meta(:title, dgettext("eventletter", "Project settings"))
    |> render("#{tab}.html")
  end

  defp current_project(conn), do: conn.assigns.current_project
end
