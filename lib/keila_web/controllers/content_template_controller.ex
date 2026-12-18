defmodule KeilaWeb.ContentTemplateController do
  @moduledoc """
  Campaign templates (ADR 0010): list, create, edit, duplicate and delete
  templates, and create a campaign from one.
  """
  use KeilaWeb, :controller
  import Phoenix.LiveView.Controller

  alias Keila.ContentTemplates
  alias Keila.ContentTemplates.{ContentTemplate, FromDrafts}

  plug :authorize when action not in [:index, :new, :create, :drafts, :convert_drafts]

  def index(conn, _params) do
    conn
    |> assign(:content_templates, ContentTemplates.list_project_templates(project_id(conn)))
    |> put_meta(:title, dgettext("eventletter", "Campaign templates"))
    |> render("index.html")
  end

  def new(conn, _params) do
    render_new(conn, Ecto.Changeset.change(%ContentTemplate{}), %{}, nil)
  end

  def create(conn, %{"content_template" => params}) do
    case ContentTemplates.create_campaign_template(project_id(conn), params) do
      {:ok, template} ->
        redirect(conn,
          to: Routes.content_template_path(conn, :edit, project_id(conn), template.id)
        )

      {:error, %Ecto.Changeset{} = changeset} ->
        render_new(conn, %{changeset | action: :insert}, params, nil)

      {:error, reason} ->
        render_new(conn, Ecto.Changeset.change(%ContentTemplate{}), params, reason)
    end
  end

  def drafts(conn, params) do
    prefix = params["prefix"]

    conn
    |> assign(:drafts, FromDrafts.drafts(project_id(conn), prefix))
    |> assign(:prefix, prefix || "")
    |> put_meta(:title, dgettext("eventletter", "Create templates from drafts"))
    |> render("from_drafts.html")
  end

  def convert_drafts(conn, params) do
    ids = Map.get(params, "campaign_ids", [])
    prefix = params["prefix"]
    # Eventletter: deleting a draft needs the right to delete (ADR 0028)
    delete? = params["delete"] == "true" and KeilaWeb.EventletterPermissions.may?(conn, :manage)

    case FromDrafts.convert(project_id(conn), ids, prefix: prefix, delete: delete?) do
      {:ok, templates} ->
        conn
        |> put_flash(
          :info,
          dngettext(
            "eventletter",
            "%{count} template created.",
            "%{count} templates created.",
            length(templates)
          )
        )
        |> redirect(to: Routes.content_template_path(conn, :index, project_id(conn)))

      {:error, reason, templates} ->
        conn
        |> put_flash(
          :error,
          dngettext(
            "eventletter",
            "Stopped after %{count} template: %{reason}",
            "Stopped after %{count} templates: %{reason}",
            length(templates),
            reason: error_text(reason)
          )
        )
        |> redirect(to: Routes.content_template_path(conn, :drafts, project_id(conn)))
    end
  end

  def edit(conn, _params) do
    project = conn.assigns.current_project

    live_render(conn, KeilaWeb.ContentTemplateEditLive,
      session: %{
        # Eventletter: checked again on the live connection (ADR 0028)
        "auth" => KeilaWeb.LiveAuth.session(conn),
        # Eventletter: IDs only, whoever has the page can read the session
        "current_project_id" => project.id,
        "content_template_id" => conn.assigns.content_template.id,
        "locale" => Gettext.get_locale(),
        # Eventletter: the file library checks the role of this user (ADR 0028)
        "user_id" => conn.assigns.current_user.id
      }
    )
  end

  def file(conn, %{"file_id" => file_id}) do
    case Keila.ContentTemplates.Files.get(conn.assigns.content_template, file_id) do
      nil -> raise KeilaWeb.NotFoundError
      file -> KeilaWeb.PrivateFile.send_download(conn, file)
    end
  end

  def duplicate(conn, _params) do
    template = conn.assigns.content_template
    name = dgettext("eventletter", "%{name} (copy)", name: template.name)

    case ContentTemplates.duplicate_template(template, name) do
      {:ok, copy} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Template duplicated."))
        |> redirect(to: Routes.content_template_path(conn, :edit, project_id(conn), copy.id))

      {:error, reason} ->
        conn
        |> put_flash(:error, error_text(reason))
        |> redirect(to: Routes.content_template_path(conn, :index, project_id(conn)))
    end
  end

  def delete(conn, _params) do
    :ok = ContentTemplates.delete_template(conn.assigns.content_template)

    conn
    |> put_flash(:info, dgettext("eventletter", "Template deleted."))
    |> redirect(to: Routes.content_template_path(conn, :index, project_id(conn)))
  end

  def create_campaign(conn, _params) do
    case ContentTemplates.create_campaign(conn.assigns.content_template) do
      {:ok, campaign} ->
        conn
        |> put_flash(
          :info,
          dgettext(
            "eventletter",
            "Campaign created from the template. Check the date and texts before sending."
          )
        )
        |> redirect(to: Routes.campaign_path(conn, :edit, project_id(conn), campaign.id))

      {:error, _changeset} ->
        conn
        |> put_flash(
          :error,
          dgettext(
            "eventletter",
            "The campaign could not be created. Open the template and check its subject."
          )
        )
        |> redirect(to: Routes.content_template_path(conn, :index, project_id(conn)))
    end
  end

  defp render_new(conn, changeset, params, error) do
    layouts =
      project_id(conn)
      |> Keila.Templates.get_project_templates()
      |> Enum.group_by(& &1.type)

    conn
    |> assign(:changeset, changeset)
    |> assign(:subject, params["subject"])
    |> assign(:type, params["type"] || "markdown")
    |> assign(:layouts, layouts)
    |> assign(:selected_layout, params["template_id"])
    |> assign(:error, error)
    |> put_status(if(changeset.action || error, do: 400, else: 200))
    |> put_meta(:title, dgettext("eventletter", "New campaign template"))
    |> render("new.html")
  end

  defp error_text(reason), do: KeilaWeb.ContentTemplateView.error_message(reason)

  defp authorize(conn, _opts) do
    case ContentTemplates.get_project_template(project_id(conn), conn.path_params["id"]) do
      %ContentTemplate{kind: :campaign} = template -> assign(conn, :content_template, template)
      _ -> raise KeilaWeb.NotFoundError
    end
  end

  defp project_id(conn), do: conn.assigns.current_project.id
end
