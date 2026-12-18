defmodule KeilaWeb.ContentTemplateEditLive do
  @moduledoc """
  Editor of a campaign template (ADR 0010). It uses the same email editor
  and settings dialog as Keila's campaign editor; the content is kept in an
  unsaved `Campaign` and stored as the template's payload on save.
  """
  use KeilaWeb, :live_view

  alias Keila.ContentTemplates
  alias Keila.ContentTemplates.Files
  alias Keila.Mailings.Campaign

  @impl true
  def mount(_params, session, socket) do
    Gettext.put_locale(session["locale"])

    # Eventletter: the session holds IDs only, the records are loaded here
    project = Keila.Projects.get_project(session["current_project_id"])
    template_id = session["content_template_id"]
    content_template = ContentTemplates.get_project_template(project.id, template_id)
    campaign = ContentTemplates.to_campaign(content_template)
    changeset = Ecto.Changeset.change(campaign, %{})

    socket =
      socket
      # Eventletter: for the file library (ADR 0028)
      |> assign(:user_id, session["user_id"])
      |> assign(:current_project, project)
      |> assign(:content_template, content_template)
      |> assign(:template_changeset, Ecto.Changeset.change(content_template))
      |> assign(:campaign, campaign)
      |> assign(:senders, Keila.Mailings.get_project_senders(project.id))
      |> assign(:segments, Keila.Contacts.get_project_segments(project.id))
      |> assign(:templates, Keila.Templates.get_project_templates(project.id))
      |> assign(:changeset, changeset)
      |> assign(:settings_changeset, changeset)
      |> assign(:files, Files.list(content_template))
      |> assign(:file_error, nil)
      # Deleting a file is for those who are responsible, as for event templates
      |> assign(
        :may_manage,
        Keila.Roles.allows?(Keila.Roles.role(project.id, session["user_id"]), :manage)
      )
      |> allow_upload(:file,
        accept: [".pdf"],
        max_entries: 1,
        # Eventletter: no uploads in the demo instance (ADR 0021)
        max_file_size: Keila.Demo.max_upload_size(Keila.Events.Attachment.max_byte_size()),
        auto_upload: true,
        progress: &handle_file_progress/3
      )

    {:ok, socket}
  end

  # Files are stored as soon as the upload is complete, independently of
  # saving the template.
  defp handle_file_progress(:file, entry, socket) do
    if entry.done? and KeilaWeb.LiveAuth.allowed?(socket) do
      template = socket.assigns.content_template

      result =
        consume_uploaded_entry(socket, entry, fn %{path: path} ->
          {:ok, Files.add(template, %{path: path, filename: entry.client_name})}
        end)

      case result do
        {:ok, _file} ->
          {:noreply, socket |> assign(:file_error, nil) |> assign(:files, Files.list(template))}

        {:error, reason} ->
          {:noreply, assign(socket, :file_error, KeilaWeb.CampaignView.attachment_error(reason))}
      end
    else
      {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    Phoenix.View.render(KeilaWeb.ContentTemplateView, "edit_live.html", assigns)
  end

  @impl true
  def handle_event("update", params, socket) do
    socket =
      socket
      |> put_changesets(merged_changeset(socket, params["campaign"]))
      |> put_template_changeset(params["content_template"])

    {:noreply, socket}
  end

  def handle_event("update-settings", params, socket) do
    changeset = merged_changeset(socket, params["campaign"])

    if changeset.valid? do
      {:noreply,
       socket
       |> put_changesets(changeset)
       |> push_event("settings_validated", %{valid: true})}
    else
      {:noreply,
       socket
       |> assign(:settings_changeset, %{changeset | action: :update})
       |> push_event("settings_validated", %{valid: false})}
    end
  end

  def handle_event("save", params, socket) do
    changeset = merged_changeset(socket, params["campaign"])

    if changeset.valid? do
      campaign = Ecto.Changeset.apply_changes(changeset)
      template = socket.assigns.content_template

      case ContentTemplates.put_campaign(template, campaign, params["content_template"] || %{}) do
        {:ok, template} ->
          {:noreply,
           socket
           |> put_flash(:info, dgettext("eventletter", "Template saved."))
           |> redirect(to: Routes.content_template_path(socket, :index, template.project_id))}

        {:error, template_changeset} ->
          {:noreply,
           socket
           |> put_changesets(changeset)
           |> assign(:template_changeset, %{template_changeset | action: :update})}
      end
    else
      {:noreply, put_changesets(socket, %{changeset | action: :update})}
    end
  end

  def handle_event("validate-attachment", _params, socket), do: {:noreply, socket}

  def handle_event("remove-file", %{"id" => id}, socket) do
    template = socket.assigns.content_template

    # The role is looked up again: it can have changed since the page was opened.
    if may_manage?(socket) do
      _ = Files.delete(template, id)
      {:noreply, socket |> assign(:file_error, nil) |> assign(:files, Files.list(template))}
    else
      {:noreply, assign(socket, :may_manage, false)}
    end
  end

  defp may_manage?(socket) do
    project_id = socket.assigns.content_template.project_id

    case socket.assigns[:live_auth] do
      %{user_id: user_id} when not is_nil(user_id) ->
        # a person who is no longer a member has no role entry and would count as responsible
        not is_nil(Keila.Projects.get_user_project(user_id, project_id)) and
          Keila.Roles.allows?(Keila.Roles.role(project_id, user_id), :manage)

      _other ->
        false
    end
  end

  @doc """
  Called from Keila's campaign editor: saves the campaign's current content,
  including unsaved changes, as a new template named after its subject and
  opens the template.
  """
  def save_campaign_as_template(socket) do
    campaign = Ecto.Changeset.apply_changes(socket.assigns.changeset)
    name = campaign.subject |> to_string() |> String.trim()
    name = if name == "", do: dgettext("eventletter", "New template"), else: name

    case ContentTemplates.create_template_from_campaign(campaign, name) do
      {:ok, template} ->
        {:noreply,
         socket
         |> put_flash(
           :info,
           dgettext("eventletter", "Saved as template. The campaign is unchanged.")
         )
         |> redirect(
           to: Routes.content_template_path(socket, :edit, template.project_id, template.id)
         )}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, KeilaWeb.ContentTemplateView.error_message(reason))}
    end
  end

  # Content changed by the email editor component (e.g. merged template slots).
  @impl true
  def handle_info({:email_editor, params}, socket) do
    {:noreply, put_changesets(socket, merged_changeset(socket, params))}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp put_changesets(socket, changeset) do
    socket
    |> assign(:changeset, changeset)
    |> assign(:settings_changeset, changeset)
  end

  defp put_template_changeset(socket, params) when is_map(params) do
    changeset =
      Ecto.Changeset.cast(socket.assigns.content_template, params, [:name, :description])

    assign(socket, :template_changeset, changeset)
  end

  defp put_template_changeset(socket, _params), do: socket

  defp merged_changeset(socket, params) do
    params = maybe_parse_json_body(params || %{})

    merged_params =
      Campaign.preview_changeset(socket.assigns.changeset, params)
      |> Map.fetch!(:params)
      |> then(fn params -> params || %{} end)

    Campaign.preview_changeset(socket.assigns.campaign, merged_params)
  end

  defp maybe_parse_json_body(%{"json_body" => raw} = params) when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, json_body} -> Map.replace!(params, "json_body", json_body)
      _other -> params
    end
  end

  defp maybe_parse_json_body(params), do: params
end
