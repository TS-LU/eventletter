defmodule KeilaWeb.EventTemplateController do
  @moduledoc """
  Event templates (ADR 0010, part 2): list, create, edit, duplicate and
  delete them, keep their files, create a draft event from one, and save an
  event as template.
  """
  use KeilaWeb, :controller

  alias Keila.ContentTemplates
  alias Keila.ContentTemplates.{ContentTemplate, EventTemplates, Files}

  plug :authorize when action not in [:index, :new, :create, :from_event]

  def index(conn, _params) do
    conn
    |> assign(
      :content_templates,
      ContentTemplates.list_project_templates(project_id(conn), :event)
    )
    |> put_meta(:title, dgettext("eventletter", "Event templates"))
    |> render("index.html")
  end

  def new(conn, _params) do
    render_form(conn, Ecto.Changeset.change(%ContentTemplate{kind: :event, payload: %{}}), :new)
  end

  def create(conn, %{"event_template" => params}) do
    case EventTemplates.create(project_id(conn), params) do
      {:ok, template} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Template saved."))
        |> redirect(to: Routes.event_template_path(conn, :edit, project_id(conn), template.id))

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, %{changeset | action: :insert}, :new)

      {:error, reason} ->
        conn
        |> put_flash(:error, KeilaWeb.ContentTemplateView.error_message(reason))
        |> redirect(to: Routes.event_template_path(conn, :index, project_id(conn)))
    end
  end

  def edit(conn, _params) do
    render_form(conn, Ecto.Changeset.change(conn.assigns.content_template), :edit)
  end

  def update(conn, %{"event_template" => params}) do
    case EventTemplates.update(conn.assigns.content_template, params) do
      {:ok, _template} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Template saved."))
        |> redirect(to: Routes.event_template_path(conn, :index, project_id(conn)))

      {:error, changeset} ->
        render_form(conn, %{changeset | action: :update}, :edit)
    end
  end

  def delete(conn, _params) do
    :ok = ContentTemplates.delete_template(conn.assigns.content_template)

    conn
    |> put_flash(:info, dgettext("eventletter", "Template deleted."))
    |> redirect(to: Routes.event_template_path(conn, :index, project_id(conn)))
  end

  def duplicate(conn, _params) do
    template = conn.assigns.content_template
    name = dgettext("eventletter", "%{name} (copy)", name: template.name)

    case ContentTemplates.duplicate_template(template, name) do
      {:ok, copy} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Template duplicated."))
        |> redirect(to: Routes.event_template_path(conn, :edit, project_id(conn), copy.id))

      {:error, reason} ->
        conn
        |> put_flash(:error, KeilaWeb.ContentTemplateView.error_message(reason))
        |> redirect(to: Routes.event_template_path(conn, :index, project_id(conn)))
    end
  end

  def create_event(conn, params) do
    template = conn.assigns.content_template
    actor = {:user, conn.assigns.current_user.id}

    case EventTemplates.create_event(template, params["date"], actor) do
      {:ok, event} ->
        conn
        |> put_flash(
          :info,
          dgettext(
            "eventletter",
            "Draft event created from the template. Check it, add invitees and send the invitations."
          )
        )
        |> redirect(to: Routes.event_path(conn, :show, project_id(conn), event.id))

      {:error, :invalid_date} ->
        conn
        |> put_flash(:error, dgettext("eventletter", "Please choose a date."))
        |> redirect(to: Routes.event_template_path(conn, :index, project_id(conn)))

      {:error, _changeset} ->
        conn
        |> put_flash(
          :error,
          dgettext(
            "eventletter",
            "The event could not be created. Open the template and check it."
          )
        )
        |> redirect(to: Routes.event_template_path(conn, :index, project_id(conn)))
    end
  end

  def from_event(conn, %{"id" => event_id}) do
    project_id = project_id(conn)

    case get_event(project_id, event_id) do
      nil ->
        raise KeilaWeb.NotFoundError

      event ->
        case EventTemplates.create_from_event(event, event.title) do
          {:ok, template} ->
            conn
            |> put_flash(
              :info,
              dgettext("eventletter", "Saved as template. The event is unchanged.")
            )
            |> redirect(to: Routes.event_template_path(conn, :edit, project_id, template.id))

          {:error, reason} ->
            conn
            |> put_flash(:error, KeilaWeb.ContentTemplateView.error_message(reason))
            |> redirect(to: Routes.event_path(conn, :show, project_id, event.id))
        end
    end
  end

  def add_file(conn, %{"file" => %Plug.Upload{} = upload}) do
    template = conn.assigns.content_template

    case Files.add(template, %{path: upload.path, filename: upload.filename}) do
      {:ok, file} ->
        put_flash(conn, :info, dgettext("eventletter", "%{file} was added.", file: file.filename))

      {:error, reason} ->
        put_flash(conn, :error, KeilaWeb.CampaignView.attachment_error(reason))
    end
    |> redirect(to: Routes.event_template_path(conn, :edit, project_id(conn), template.id))
  end

  def add_file(conn, _params) do
    conn
    |> put_flash(:error, dgettext("eventletter", "Please choose a PDF file."))
    |> redirect(
      to:
        Routes.event_template_path(
          conn,
          :edit,
          project_id(conn),
          conn.assigns.content_template.id
        )
    )
  end

  def file(conn, %{"file_id" => file_id}) do
    case Files.get(conn.assigns.content_template, file_id) do
      nil -> raise KeilaWeb.NotFoundError
      file -> KeilaWeb.PrivateFile.send_download(conn, file)
    end
  end

  def delete_file(conn, %{"file_id" => file_id}) do
    template = conn.assigns.content_template
    _ = Files.delete(template, file_id)

    conn
    |> put_flash(:info, dgettext("eventletter", "The file was removed."))
    |> redirect(to: Routes.event_template_path(conn, :edit, project_id(conn), template.id))
  end

  defp get_event(project_id, event_id) do
    Keila.Events.get_project_event(project_id, event_id)
  rescue
    Ecto.Query.CastError -> nil
  end

  defp render_form(conn, changeset, mode) do
    project_id = project_id(conn)

    conn
    |> assign(:changeset, changeset)
    |> assign(:mode, mode)
    |> assign(:types, Keila.Events.get_project_types(project_id))
    |> assign(:senders, Keila.Mailings.get_project_senders(project_id))
    |> assign(:layouts, Keila.Templates.get_project_templates(project_id))
    |> assign(
      :files,
      if(mode == :edit, do: Files.list(conn.assigns.content_template), else: [])
    )
    |> put_status(if(changeset.action, do: 400, else: 200))
    |> put_meta(:title, dgettext("eventletter", "Event template"))
    |> render("form.html")
  end

  defp authorize(conn, _opts) do
    case ContentTemplates.get_project_template(project_id(conn), conn.path_params["id"]) do
      %ContentTemplate{kind: :event} = template -> assign(conn, :content_template, template)
      _ -> raise KeilaWeb.NotFoundError
    end
  end

  defp project_id(conn), do: conn.assigns.current_project.id
end
