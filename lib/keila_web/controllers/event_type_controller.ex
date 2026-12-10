defmodule KeilaWeb.EventTypeController do
  use KeilaWeb, :controller

  alias Keila.Events
  alias Keila.Events.EventType

  plug :authorize when action in [:edit, :update, :delete, :add_reminder, :delete_reminder]

  def index(conn, _params) do
    conn
    |> assign(:types, Events.get_project_types(current_project(conn).id))
    |> put_meta(:title, dgettext("eventletter", "Event types"))
    |> render("index.html")
  end

  def new(conn, _params) do
    render_form(conn, Ecto.Changeset.change(%EventType{}))
  end

  def create(conn, %{"event_type" => params}) do
    project = current_project(conn)

    case Events.create_type(project.id, params) do
      {:ok, _type} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Event type saved."))
        |> redirect(to: Routes.event_type_path(conn, :index, project.id))

      {:error, changeset} ->
        render_form(conn, changeset)
    end
  end

  def edit(conn, _params) do
    render_form(conn, Ecto.Changeset.change(conn.assigns.type))
  end

  def update(conn, %{"event_type" => params}) do
    project = current_project(conn)

    case Events.update_type(conn.assigns.type, params) do
      {:ok, _type} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Event type saved."))
        |> redirect(to: Routes.event_type_path(conn, :index, project.id))

      {:error, changeset} ->
        render_form(conn, changeset)
    end
  end

  def delete(conn, _params) do
    {:ok, _} = Events.delete_type(conn.assigns.type)
    redirect(conn, to: Routes.event_type_path(conn, :index, current_project(conn).id))
  end

  def add_reminder(conn, %{"reminder" => params}) do
    type = conn.assigns.type

    conn =
      case Events.Reminders.add_rule(type, params) do
        {:ok, _rule} -> put_flash(conn, :info, dgettext("eventletter", "Reminder added."))
        {:error, _changeset} -> put_flash(conn, :error, KeilaWeb.EventView.reminder_error())
      end

    redirect(conn, to: edit_path(conn, type) <> "#reminders")
  end

  def delete_reminder(conn, %{"rule_id" => rule_id}) do
    type = conn.assigns.type
    Events.Reminders.delete_rule(type, rule_id)
    redirect(conn, to: edit_path(conn, type) <> "#reminders")
  end

  defp edit_path(conn, type),
    do: Routes.event_type_path(conn, :edit, current_project(conn).id, type.id)

  defp render_form(conn, changeset) do
    project = current_project(conn)

    conn
    |> assign(:changeset, changeset)
    |> assign(:reminder_rules, reminder_rules(changeset.data))
    |> assign(:senders, Keila.Mailings.get_project_senders(project.id))
    |> assign(:templates, Keila.Templates.get_project_templates(project.id))
    |> put_meta(:title, dgettext("eventletter", "Event type"))
    |> render("form.html")
  end

  defp authorize(conn, _opts) do
    case Events.get_project_type(current_project(conn).id, conn.path_params["id"]) do
      nil -> raise KeilaWeb.NotFoundError
      type -> assign(conn, :type, type)
    end
  end

  defp reminder_rules(%EventType{id: nil}), do: []
  defp reminder_rules(%EventType{} = type), do: Events.Reminders.list_rules(type)

  defp current_project(conn), do: conn.assigns.current_project
end
