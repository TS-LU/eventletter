defmodule KeilaWeb.ThemeController do
  @moduledoc """
  Settings page for the theme of a project (ADR 0004).
  """
  use KeilaWeb, :controller

  alias Keila.Themes

  def edit(conn, _params) do
    settings = Themes.get_or_new_project_settings(current_project(conn).id)
    render_form(conn, Themes.change_project_settings(settings))
  end

  def update(conn, %{"theme" => params}) do
    project = current_project(conn)

    result =
      Keila.Repo.transact(fn ->
        with {:ok, settings} <- Themes.update_project_settings(project.id, params),
             :ok <- maybe_put_logo(project.id, params) do
          {:ok, settings}
        end
      end)

    with {:ok, _settings} <- result do
      conn
      |> put_flash(:info, dgettext("eventletter", "Theme saved."))
      |> redirect(to: Routes.theme_path(conn, :edit, project.id))
    else
      {:error, %Ecto.Changeset{} = changeset} ->
        conn
        |> put_status(400)
        |> render_form(changeset)

      {:error, reason} ->
        settings = Themes.get_or_new_project_settings(project.id)

        conn
        |> put_status(400)
        |> put_flash(:error, logo_error(reason))
        |> render_form(Themes.change_project_settings(settings, params))
    end
  end

  def update(conn, _params),
    do: redirect(conn, to: Routes.theme_path(conn, :edit, current_project(conn).id))

  def delete_logo(conn, _params) do
    project = current_project(conn)
    :ok = Themes.delete_project_logo(project.id)

    conn
    |> put_flash(:info, dgettext("eventletter", "Logo removed."))
    |> redirect(to: Routes.theme_path(conn, :edit, project.id))
  end

  defp maybe_put_logo(project_id, %{"logo" => %Plug.Upload{path: path}}) do
    with {:ok, data} <- File.read(path),
         {:ok, _} <- Themes.put_project_logo(project_id, data) do
      :ok
    end
  end

  defp maybe_put_logo(_project_id, _params), do: :ok

  defp logo_error(:too_large),
    do: dgettext("eventletter", "The logo is too large (at most 500 KB).")

  defp logo_error(:invalid_type),
    do: dgettext("eventletter", "The logo must be a PNG or SVG file.")

  defp logo_error(_reason), do: dgettext("eventletter", "The logo could not be saved.")

  defp render_form(conn, changeset) do
    project = current_project(conn)

    conn
    |> assign(:changeset, changeset)
    |> assign(:preview_theme, preview_theme(project.id, changeset))
    |> put_meta(:title, dgettext("eventletter", "Theme"))
    |> render("edit.html")
  end

  # The theme as it would look with the values in the form; the stored
  # theme if the form is invalid.
  defp preview_theme(project_id, changeset) do
    if changeset.valid?,
      do: Themes.preview_theme(project_id, Ecto.Changeset.apply_changes(changeset)),
      else: Themes.get_theme(project_id)
  end

  defp current_project(conn), do: conn.assigns.current_project
end
