defmodule KeilaWeb.CampaignEditLive do
  use KeilaWeb, :live_view
  require Keila

  alias Keila.Accounts
  alias Keila.Mailings

  @impl true
  def mount(_params, session, socket) do
    Gettext.put_locale(session["locale"])

    # Eventletter: the session holds IDs only, the records are loaded here
    project = Keila.Projects.get_project(session["current_project_id"])
    senders = Mailings.get_project_senders(project.id)
    segments = Keila.Contacts.get_project_segments(project.id)
    templates = Keila.Templates.get_project_templates(project.id)
    # Deleted while the page was open: the page is loaded again and says so
    campaign =
      Mailings.get_project_campaign(project.id, session["campaign_id"]) ||
        raise KeilaWeb.NotFoundError

    changeset = Ecto.Changeset.change(campaign, %{})
    account = Keila.Accounts.get_user_account(session["user_id"])

    socket =
      socket
      |> assign(:current_project, project)
      |> assign(:campaign, campaign)
      |> attach_hook(:sending_held, :handle_event, &refuse_while_held/3)
      # Eventletter: due while sending was held (ADR 0036)
      |> assign(
        :missed_by_hold,
        Keila.Operations.Sending.missed?(campaign, Keila.Operations.Sending.state())
      )
      |> assign(:senders, senders)
      |> assign(:segments, segments)
      |> assign(:templates, templates)
      |> assign(:changeset, changeset)
      |> assign(:settings_changeset, changeset)
      |> assign(:account, account)
      |> assign(:subscription_required, false)
      |> assign(:onboarding_required, false)
      |> assign(:send_preview_error, nil)
      |> assign(:attachments, Mailings.CampaignAttachments.list(campaign))
      |> assign(:attachment_error, nil)
      |> assign_dossiers()
      # Eventletter: link back to the assistant (ADR 0022)
      |> assign(:assistant, session["assistant"] == true)
      |> allow_upload(:attachment,
        accept: [".pdf"],
        max_entries: 1,
        # Eventletter: no uploads in the demo instance (ADR 0021)
        max_file_size: Keila.Demo.max_upload_size(Keila.Events.Attachment.max_byte_size()),
        auto_upload: true,
        progress: &handle_attachment_progress/3
      )
      |> put_recipient_count()
      # Eventletter: no sending in the demo instance (ADR 0021)
      |> Keila.Demo.lock_live_sending()
      # Eventletter: sending needs the role for it (ADR 0028)
      |> KeilaWeb.CampaignSendGuard.attach(session)

    {:ok, socket}
  end

  # Eventletter: nothing is sent while sending is held (ADR 0036)
  defp refuse_while_held(event, _params, socket) when event in ["send", "send-preview"] do
    if Keila.Operations.Sending.held?() do
      message =
        dgettext("eventletter", "Sending is held. Nothing is sent until it is released.")

      {:halt, put_flash(socket, :error, message)}
    else
      {:cont, socket}
    end
  end

  defp refuse_while_held(_event, _params, socket), do: {:cont, socket}

  # Files of the campaign (ADR 0005). Uploads are stored as soon as they
  # are complete, independently of saving the campaign.
  defp handle_attachment_progress(:attachment, entry, socket) do
    # Eventletter: the role is checked here as well (ADR 0028)
    if entry.done? and KeilaWeb.LiveAuth.allowed?(socket) and
         KeilaWeb.CampaignSendGuard.may_change?(socket) do
      result =
        consume_uploaded_entry(socket, entry, fn %{path: path} ->
          {:ok,
           Mailings.CampaignAttachments.add(socket.assigns.campaign, %{
             path: path,
             filename: entry.client_name
           })}
        end)

      case result do
        {:ok, _attachment} ->
          {:noreply,
           socket
           |> assign(:attachment_error, nil)
           |> assign(:attachments, Mailings.CampaignAttachments.list(socket.assigns.campaign))}

        {:error, reason} ->
          {:noreply,
           assign(socket, :attachment_error, KeilaWeb.CampaignView.attachment_error(reason))}
      end
    else
      {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    Phoenix.View.render(KeilaWeb.CampaignView, "edit_live.html", assigns)
  end

  @impl true
  def handle_event("update", params, socket) do
    changeset = merged_changeset(socket, params["campaign"])

    socket =
      socket
      |> put_changesets(changeset)
      |> put_recipient_count()

    {:noreply, socket}
  end

  def handle_event("update-settings", params, socket) do
    changeset = merged_changeset(socket, params["campaign"])

    if changeset.valid? do
      socket =
        socket
        |> file_in_dossiers(params["dossiers"])
        |> put_changesets(changeset)
        |> put_recipient_count()
        |> push_event("settings_validated", %{valid: true})

      {:noreply, socket}
    else
      socket =
        socket
        |> assign(:settings_changeset, %{changeset | action: :update})
        |> push_event("settings_validated", %{valid: false})

      {:noreply, socket}
    end
  end

  def handle_event("save", params, socket) do
    changeset = merged_changeset(socket, params["campaign"])
    merged_params = changeset.params || %{}

    Mailings.update_campaign(socket.assigns.campaign.id, merged_params, false)
    |> case do
      {:ok, campaign} ->
        {:noreply,
         redirect(socket, to: Routes.campaign_path(socket, :index, campaign.project_id))}

      {:error, changeset} ->
        {:noreply, put_changesets(socket, changeset)}
    end
  end

  def handle_event("send", _, socket) do
    params = socket.assigns.changeset.params || %{}

    Mailings.update_campaign(socket.assigns.campaign.id, params, true)
    |> case do
      {:ok, campaign} ->
        Mailings.deliver_campaign_async(campaign.id)

        {:noreply,
         redirect(socket,
           to: Routes.campaign_path(socket, :stats, campaign.project_id, campaign.id)
         )}

      {:error, changeset} ->
        {:noreply, put_changesets(socket, changeset)}
    end
  end

  def handle_event("schedule", params, socket) do
    scheduled_for =
      with schedule_params when is_map(schedule_params) <- params["schedule"],
           {:ok, date} <- Date.from_iso8601(schedule_params["date"]),
           {:ok, time} <- Time.from_iso8601(schedule_params["time"] <> ":00"),
           {:ok, datetime} <- DateTime.new(date, time, schedule_params["timezone"]),
           {:ok, scheduled_for} <- DateTime.shift_zone(datetime, "Etc/UTC") do
        scheduled_for
      else
        _ -> nil
      end

    params = socket.assigns.changeset.params || %{}

    with {:ok, campaign} <-
           Mailings.update_campaign(socket.assigns.campaign.id, params, true),
         {:ok, campaign} <-
           Mailings.schedule_campaign(campaign.id, %{scheduled_for: scheduled_for}) do
      {:noreply, redirect(socket, to: Routes.campaign_path(socket, :index, campaign.project_id))}
    else
      {:error, changeset} ->
        {:noreply, put_changesets(socket, changeset)}
    end
  end

  def handle_event("unschedule", _params, socket) do
    handle_event("schedule", %{}, socket)
  end

  # TODO: This should be re-implemented at the context module level once
  # the campaign refactor is complete (see https://github.com/pentacent/keila/issues/355)
  def handle_event("send-preview", %{"emails" => raw_emails}, socket) do
    with {:ok, contacts} <- get_preview_contacts(socket, raw_emails),
         {:ok, campaign} <- get_preview_campaign(socket),
         {:ok, sender} <- get_preview_sender(socket, campaign.sender_id),
         :ok <- ensure_account_has_subscription(socket.assigns.account),
         :ok <- ensure_account_active(socket.assigns.account),
         :ok <- maybe_consume_preview_credits(socket.assigns.account, contacts),
         :ok <- send_previews(socket, contacts, campaign, sender) do
      {:noreply, socket |> push_event("preview-sent", %{})}
    else
      {:error, :subscription_required} -> {:noreply, assign(socket, :subscription_required, true)}
      {:error, :onboarding_required} -> {:noreply, assign(socket, :onboarding_required, true)}
      {:error, message} -> {:noreply, assign(socket, :send_preview_error, message)}
    end
  end

  def handle_event("validate-attachment", _params, socket), do: {:noreply, socket}

  def handle_event("remove-attachment", %{"id" => id}, socket) do
    case Mailings.CampaignAttachments.delete(socket.assigns.campaign, id) do
      :ok ->
        {:noreply,
         socket
         |> assign(:attachment_error, nil)
         |> assign(:attachments, Mailings.CampaignAttachments.list(socket.assigns.campaign))}

      {:error, reason} ->
        {:noreply,
         assign(socket, :attachment_error, KeilaWeb.CampaignView.attachment_error(reason))}
    end
  end

  def handle_event("dismiss-preview-error", _, socket) do
    {:noreply,
     socket
     |> assign(:send_preview_error, nil)
     |> assign(:subscription_required, false)
     |> assign(:onboarding_required, false)}
  end

  # Eventletter: save the campaign's content as a template (ADR 0010)
  def handle_event("save-as-template", _params, socket),
    do: KeilaWeb.ContentTemplateEditLive.save_campaign_as_template(socket)

  # Content changed by the email editor component (e.g. merged template slots).
  @impl true
  def handle_info({:email_editor, params}, socket) do
    changeset = merged_changeset(socket, params)
    {:noreply, put_changesets(socket, changeset)}
  end

  # Late replies of preview tasks and other stray messages must not crash the
  # editor.
  def handle_info(_message, socket), do: {:noreply, socket}

  defp get_preview_contacts(socket, raw_emails) do
    project = socket.assigns.current_project

    contacts =
      raw_emails
      |> String.split(",")
      |> Enum.map(&String.trim(&1))
      |> Enum.filter(&Keila.EmailAddress.valid?/1)
      |> Enum.map(fn email ->
        case Keila.Contacts.get_project_contact_by_email(project.id, email) do
          nil -> %Keila.Contacts.Contact{id: "c_id", email: email}
          contact -> contact
        end
      end)

    case length(contacts) do
      0 -> {:error, gettext("No valid email addresses entered.")}
      n when n > 5 -> {:error, gettext("Please enter no more than five addresses.")}
      _ -> {:ok, contacts}
    end
  end

  defp get_preview_campaign(socket) do
    case Ecto.Changeset.apply_action(socket.assigns.changeset, :update) do
      {:ok, campaign} -> {:ok, campaign}
      {:error, _} -> {:error, gettext("Invalid campaign settings.")}
    end
  end

  defp get_preview_sender(socket, sender_id) do
    case Enum.find(socket.assigns.senders, &(&1.id == sender_id)) do
      nil -> {:error, gettext("You must select a sender first.")}
      sender -> {:ok, sender}
    end
  end

  Keila.if_cloud do
    defp ensure_account_has_subscription(account) do
      if Keila.Accounts.has_credits?(account.id, 1) do
        :ok
      else
        {:error, :subscription_required}
      end
    end
  else
    defp ensure_account_has_subscription(_account), do: :ok
  end

  Keila.if_cloud do
    defp ensure_account_active(%{status: :active}), do: :ok
    defp ensure_account_active(_), do: {:error, :onboarding_required}
  else
    defp ensure_account_active(_project_id), do: :ok
  end

  Keila.if_cloud do
    defp maybe_consume_preview_credits(account, contacts) do
      recipients_count = length(contacts)

      case Accounts.consume_credits(account.id, recipients_count) do
        :ok ->
          :ok

        _other ->
          if is_nil(KeilaCloud.Billing.get_account_subscription(account.id)) do
            {:error, :subscription_required}
          else
            {:error, gettext("Insufficient credits.")}
          end
      end
    end
  else
    defp maybe_consume_preview_credits(account, contacts) do
      recipients_count = length(contacts)

      case Accounts.consume_credits(account.id, recipients_count) do
        :ok ->
          :ok

        _other ->
          {:error, gettext("Insufficient credits.")}
      end
    end
  end

  @preview_timeout 30_000

  # Sends the previews in parallel and waits for them, so that a delivery
  # error (for example a failed login at the mail server) is shown in the
  # dialog instead of being lost.
  defp send_previews(socket, contacts, %Mailings.Campaign{} = campaign, sender) do
    template = current_template(socket, campaign)
    subject = gettext("[Preview] %{subject}", subject: campaign.subject)

    contacts
    |> Enum.map(fn contact ->
      Task.async(fn ->
        try do
          send_preview(campaign, contact, subject, sender, template)
        rescue
          error -> {:error, error}
        end
      end)
    end)
    |> Task.yield_many(@preview_timeout)
    |> Enum.map(fn {task, result} -> result || Task.shutdown(task, :brutal_kill) || :timeout end)
    |> Enum.find_value(:ok, fn
      {:ok, {:error, reason}} -> {:error, KeilaWeb.CampaignView.preview_error(reason)}
      {:ok, _} -> nil
      {:exit, reason} -> {:error, KeilaWeb.CampaignView.preview_error(reason)}
      :timeout -> {:error, KeilaWeb.CampaignView.preview_error(:timeout)}
    end)
  end

  defp send_preview(%Mailings.Campaign{} = campaign, contact, subject, sender, template) do
    campaign = %Mailings.Campaign{campaign | subject: subject, sender: sender, template: template}

    # TODO: Once campaign sending has been refactored, enqueue these messages to ensure
    # rate limits are respected
    output = Mailings.CampaignRenderer.render_preview(campaign, contact)

    if output.valid? do
      email =
        Swoosh.Email.new()
        |> Swoosh.Email.to(contact.email)
        |> Swoosh.Email.subject(output.subject)
        |> Swoosh.Email.html_body(output.html_body)
        |> Swoosh.Email.text_body(output.text_body)

      # Test emails carry the campaign's files too (ADR 0005).
      campaign.id
      |> Mailings.CampaignAttachments.swoosh_attachments()
      |> Enum.reverse()
      |> Enum.reduce(email, &Swoosh.Email.attachment(&2, &1))
      |> Keila.Mailer.deliver_with_sender(sender)
    end
  end

  # Dossiers are a label of the campaign and not part of the email, so they are
  # stored as soon as the dialog is confirmed.
  defp file_in_dossiers(socket, params) do
    %{project_id: project_id, id: id} = socket.assigns.campaign

    case Keila.CampaignGroups.file_item(project_id, :campaign, id, params) do
      :ok ->
        assign_dossiers(socket)

      {:error, _} ->
        message = KeilaWeb.DossierPicker.error_message(params["new"])
        socket |> assign_dossiers() |> put_flash(:error, message)
    end
  end

  defp assign_dossiers(socket) do
    %{project_id: project_id, id: id} = socket.assigns.campaign

    socket
    |> assign(:dossiers, Keila.CampaignGroups.list_groups(project_id))
    |> assign(:dossier_ids, Keila.CampaignGroups.group_ids_of(:campaign, id))
  end

  defp merged_changeset(socket, params) do
    params = maybe_parse_json_body(params)

    merged_params =
      Mailings.Campaign.preview_changeset(socket.assigns.changeset, params)
      |> Map.fetch!(:params)
      |> then(fn params -> params || %{} end)

    Mailings.Campaign.preview_changeset(socket.assigns.campaign, merged_params)
  end

  defp maybe_parse_json_body(%{"json_body" => raw_json_body} = params)
       when is_binary(raw_json_body) do
    case Jason.decode(raw_json_body) do
      {:ok, json_body} -> Map.replace!(params, "json_body", json_body)
      _other -> params
    end
  end

  defp maybe_parse_json_body(params), do: params

  defp put_recipient_count(socket) do
    segment_id = Ecto.Changeset.get_field(socket.assigns.changeset, :segment_id)

    if !Map.has_key?(socket.assigns, :segment_id) ||
         Map.get(socket.assigns, :segment_id) != segment_id do
      # Eventletter: the same contacts as the delivery (ADR 0031)
      segment_filter =
        socket.assigns.segments
        |> Enum.find(&(&1.id == segment_id))
        |> Keila.Events.Registrations.audience_filter()

      filter = %{"$and" => [segment_filter, %{"status" => "active"}]}

      recipient_count =
        Keila.Contacts.get_project_contacts_count(socket.assigns.current_project.id,
          filter: filter
        )

      segment_name =
        Enum.find_value(socket.assigns.segments, &if(&1.id == segment_id, do: &1.name))

      socket
      |> assign(:segment_id, segment_id)
      |> assign(:segment_name, segment_name)
      |> assign(:recipient_count, recipient_count)
    else
      socket
    end
  end

  def put_changesets(socket, changeset) do
    socket
    |> assign(:changeset, changeset)
    |> assign(:settings_changeset, changeset)
  end

  defp current_template(socket, campaign) do
    Enum.find(socket.assigns.templates, &(&1.id == campaign.template_id))
  end
end
