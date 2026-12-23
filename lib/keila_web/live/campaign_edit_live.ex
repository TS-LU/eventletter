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
      |> attach_hook(:attachment_progress, :handle_event, &wait_for_attachment/3)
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
      # Eventletter: the overview the user confirms before sending
      |> assign(:review, nil)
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
      # Eventletter: no sending in the demo instance (ADR 0021)
      |> Keila.Demo.lock_live_sending()
      # Eventletter: sending needs the role for it (ADR 0028)
      |> KeilaWeb.CampaignSendGuard.attach(session)
      # Eventletter: events and polls inserted into the text
      |> KeilaWeb.CampaignBlocks.attach()

    {:ok, socket}
  end

  defp wait_for_attachment(event, _, socket) when event in ["send", "send-preview", "schedule"] do
    if Enum.any?(socket.assigns.uploads.attachment.entries, &(&1.valid? and not &1.done?)) do
      {:halt,
       socket
       |> put_flash(:error, dgettext("eventletter", "Wait for the upload to finish."))
       |> close_send_dialogs(event)}
    else
      {:cont, socket}
    end
  end

  defp wait_for_attachment(_, _, socket), do: {:cont, socket}

  # Eventletter: nothing is sent while sending is held (ADR 0036)
  defp refuse_while_held(event, _params, socket) when event in ["send", "send-preview"] do
    if Keila.Operations.Sending.held?() do
      message =
        dgettext("eventletter", "Sending is held. Nothing is sent until it is released.")

      {:halt, socket |> put_flash(:error, message) |> close_send_dialogs(event)}
    else
      {:cont, socket}
    end
  end

  defp refuse_while_held(_event, _params, socket), do: {:cont, socket}

  # The flash and the field errors are behind the dialog
  defp close_send_dialogs(socket, "send-preview"), do: socket
  defp close_send_dialogs(socket, _event), do: push_event(socket, "close-send-dialogs", %{})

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

    {:noreply, put_changesets(socket, changeset)}
  end

  def handle_event("update-settings", params, socket) do
    changeset = merged_changeset(socket, params["campaign"])

    if changeset.valid? do
      socket =
        socket
        |> file_in_dossiers(params["dossiers"])
        |> put_changesets(changeset)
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

  # A template includes edits still waiting for the form debounce.
  def handle_event("save", %{"save_as" => "template", "campaign" => params}, socket) do
    socket
    |> put_changesets(merged_changeset(socket, params))
    |> KeilaWeb.ContentTemplateEditLive.save_campaign_as_template()
  end

  def handle_event("save", params, socket) do
    changeset = merged_changeset(socket, params["campaign"])
    merged_params = changeset.params || %{}

    Mailings.update_campaign(socket.assigns.campaign.id, merged_params, false)
    |> case do
      {:ok, campaign} ->
        target =
          if socket.assigns.assistant do
            Routes.campaign_assistant_path(
              socket,
              :show,
              campaign.project_id,
              campaign.id,
              "review"
            )
          else
            Routes.campaign_path(socket, :index, campaign.project_id)
          end

        {:noreply, redirect(socket, to: target)}

      {:error, changeset} ->
        {:noreply, put_changesets(socket, changeset)}
    end
  end

  # Eventletter: opening the send or schedule dialog reads what would go out
  def handle_event("review", _params, socket) do
    {:noreply, assign(socket, :review, build_review(socket))}
  end

  def handle_event("send", _, socket) do
    case confirm_review(socket) do
      {:ok, socket} -> send_campaign(socket)
      {:check_again, socket} -> {:noreply, socket}
    end
  end

  def handle_event("schedule", params, socket) do
    with %{"date" => d, "time" => t, "timezone" => zone}
         when is_binary(d) and is_binary(t) and is_binary(zone) <- params["schedule"],
         {:ok, date} <- Date.from_iso8601(d),
         {:ok, time} <- Time.from_iso8601(t <> ":00"),
         {:ok, datetime} <- DateTime.new(date, time, zone),
         {:ok, scheduled_for} <- DateTime.shift_zone(datetime, "Etc/UTC") do
      case confirm_review(socket) do
        {:ok, socket} -> persist_schedule(socket, scheduled_for)
        {:check_again, socket} -> {:noreply, socket}
      end
    else
      _ ->
        changeset =
          socket.assigns.changeset
          |> Ecto.Changeset.add_error(:scheduled_for, "is invalid")
          |> Map.put(:action, :update)

        {:noreply, socket |> put_changesets(changeset) |> close_send_dialogs("schedule")}
    end
  end

  def handle_event("unschedule", _params, socket), do: persist_schedule(socket, nil)

  # TODO: This should be re-implemented at the context module level once
  # the campaign refactor is complete (see https://github.com/pentacent/keila/issues/355)
  def handle_event("send-preview", %{"emails" => raw_emails}, socket) do
    with :ok <- limit_previews(socket),
         {:ok, contacts} <- get_preview_contacts(socket, raw_emails),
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

  # Content changed by the email editor component (e.g. merged template slots).
  @impl true
  def handle_info({:email_editor, params}, socket) do
    changeset = merged_changeset(socket, params)
    {:noreply, put_changesets(socket, changeset)}
  end

  # Late replies of preview tasks and other stray messages must not crash the
  # editor.
  def handle_info(_message, socket), do: {:noreply, socket}

  # Eventletter: what the editor would send, with the chosen contact group
  # even if it has been deleted since
  defp send_params(socket) do
    Map.put(
      socket.assigns.changeset.params || %{},
      "segment_id",
      Ecto.Changeset.get_field(socket.assigns.changeset, :segment_id)
    )
  end

  defp build_review(socket),
    do: KeilaWeb.CampaignSendReview.build(socket.assigns.campaign, send_params(socket))

  # Eventletter: only what the user has just seen is sent
  defp confirm_review(socket) do
    current = build_review(socket)

    case KeilaWeb.CampaignSendReview.confirm(socket.assigns.review, current) do
      :ok -> {:ok, socket}
      {:check_again, review} -> {:check_again, assign(socket, :review, review)}
    end
  end

  defp send_campaign(socket) do
    params = send_params(socket)

    Mailings.update_campaign(socket.assigns.campaign.id, params, true)
    |> case do
      {:ok, campaign} ->
        Mailings.deliver_campaign_async(campaign.id, campaign.segment_id)

        {:noreply,
         socket
         |> push_event("campaign-sending", %{})
         |> redirect(to: Routes.campaign_path(socket, :stats, campaign.project_id, campaign.id))}

      {:error, changeset} ->
        {:noreply,
         socket
         |> put_changesets(changeset)
         |> put_flash(:error, gettext("Check campaign settings and recipients."))
         |> close_send_dialogs("send")}
    end
  end

  defp persist_schedule(socket, scheduled_for) do
    params = send_params(socket)

    # Eventletter: a refused schedule keeps the campaign as it was
    result =
      Keila.Repo.transact(fn ->
        with {:ok, campaign} <-
               Mailings.update_campaign(socket.assigns.campaign.id, params, true) do
          Mailings.schedule_campaign(
            campaign.id,
            %{scheduled_for: scheduled_for},
            campaign.segment_id
          )
        end
      end)

    case result do
      {:ok, campaign} ->
        {:noreply,
         socket
         |> push_event("campaign-sending", %{})
         |> redirect(to: Routes.campaign_path(socket, :index, campaign.project_id))}

      {:error, changeset} ->
        form = socket.assigns.changeset
        errors = Enum.uniq(changeset.errors ++ form.errors)

        {:noreply,
         socket
         |> put_changesets(%{form | errors: errors, valid?: false, action: :update})
         |> close_send_dialogs("schedule")}
    end
  end

  # Eventletter: previews go to any address, so their number is limited
  @preview_window_ms 60 * 60 * 1000
  @preview_limit 30

  defp limit_previews(socket) do
    bucket = "preview:#{socket.assigns.current_project.id}"

    case ExRated.check_rate(bucket, @preview_window_ms, @preview_limit) do
      {:ok, _count} -> :ok
      {:error, _limit} -> {:error, KeilaWeb.StepUp.locked_message()}
    end
  end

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
      # Eventletter: a preview that cannot be rendered is not reported as sent
      {:ok, {:error, :rendering_failed}} -> {:error, gettext("Invalid campaign settings.")}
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
    else
      {:error, :rendering_failed}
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

  def put_changesets(socket, changeset) do
    socket
    |> assign(:changeset, changeset)
    |> assign(:settings_changeset, changeset)
  end

  defp current_template(socket, campaign) do
    Enum.find(socket.assigns.templates, &(&1.id == campaign.template_id))
  end
end
