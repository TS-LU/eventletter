defmodule KeilaWeb.EventController do
  use KeilaWeb, :controller

  alias Keila.Events
  alias Keila.Events.Event
  alias KeilaWeb.EventView

  plug :authorize when action not in [:index, :new, :create]
  plug :require_admin when action in [:export]

  def index(conn, params) do
    project = current_project(conn)
    types = Events.get_project_types(project.id)
    series = Events.project_series_options(project.id)
    filters = EventView.list_filters(params, types, series)

    events =
      Events.get_project_events(project.id,
        period: filters.period,
        type_id: filters.type && filters.type.id,
        series_id: filters.series_id,
        states: List.wrap(filters.state),
        query: filters.query
      )

    conn
    |> assign(:events, events)
    |> assign(:counts, Events.counts_by_event(events))
    |> assign(:period, filters.period)
    |> assign(:filters, filters)
    |> assign(:types, types)
    |> assign(:series_options, series)
    |> put_meta(:title, dgettext("eventletter", "Events"))
    |> render("index.html")
  end

  def new(conn, params) do
    project = current_project(conn)
    types = Events.get_project_types(project.id)
    type = params["type_id"] && Enum.find(types, &(&1.id == params["type_id"]))

    # Eventletter: time zone, language and sender set for the project (ADR 0019)
    %Event{} = defaults = struct(%Event{}, Keila.ProjectSettings.appointment_defaults(project.id))

    event =
      if type do
        %Event{
          defaults
          | type_id: type.id,
            reply_mode: type.reply_mode,
            allow_maybe: type.allow_maybe,
            language: type.language || defaults.language,
            sender_id: type.sender_id || defaults.sender_id
        }
      else
        defaults
      end

    render_form(conn, Ecto.Changeset.change(event), :new)
  end

  def create(conn, %{"event" => params}) do
    project = current_project(conn)

    case Events.create_event(project.id, EventView.parse_local_times(params)) do
      {:ok, event} ->
        conn
        |> KeilaWeb.DossierPicker.save(:event, event)
        |> redirect(to: Routes.event_path(conn, :show, project.id, event.id))

      {:error, changeset} ->
        render_form(conn, changeset, :new)
    end
  end

  def show(conn, params) do
    event = conn.assigns.event
    filter = EventView.parse_filter(event, params["filter"])
    query = String.trim(params["q"] || "")

    all_participants = Events.get_event_participants(event)
    delivery = Events.delivery_statuses(event, all_participants)
    delivery_failed? = params["delivery"] == "failed"

    participants =
      all_participants
      |> EventView.filter_participants(filter, query)
      |> Enum.filter(&(not delivery_failed? or delivery[&1.id] == :failed))

    conn
    |> assign(:tab, EventView.tab(event, params))
    |> assign(:participants, participants)
    |> assign(:delivery, delivery)
    |> assign(:delivery_failed?, delivery_failed?)
    |> assign(:delivery_failed_count, Enum.count(delivery, fn {_id, s} -> s == :failed end))
    |> assign(:filter, filter)
    |> assign(:query, query)
    |> assign(:counts, Events.counts(event))
    |> assign(:audit_entries, Events.get_audit_entries(event, 50))
    |> assign(:attachments, Events.get_event_attachments(event))
    |> assign(:pending_update?, pending_update?(event))
    |> assign(:reminders, Events.Reminders.planned(event))
    |> assign(:messages, Events.EventMessages.list_messages(event))
    |> assign(:attendance_counts, Events.attendance_counts(event))
    |> assign(:helper_lists, Keila.Polls.helper_lists_of_event(event))
    |> put_meta(:title, event.title)
    |> render("show.html")
  end

  def edit(conn, _params) do
    render_form(conn, Ecto.Changeset.change(conn.assigns.event), :edit)
  end

  def update(conn, %{"event" => params}) do
    event = conn.assigns.event

    case Events.update_event(event, EventView.parse_local_times(params), actor(conn)) do
      {:ok, updated} ->
        conn
        |> maybe_flash_update(event, updated)
        |> KeilaWeb.DossierPicker.save(:event, updated)
        |> redirect(to: show_path(conn, updated))

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, changeset, :edit)

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: show_path(conn, event))
    end
  end

  defp maybe_flash_update(conn, old, new) do
    if new.version != old.version and new.invitations_sent_at do
      put_flash(
        conn,
        :info,
        dgettext(
          "eventletter",
          "The event has changed. Send an update email to the participants if needed."
        )
      )
    else
      put_flash(conn, :info, dgettext("eventletter", "Event saved."))
    end
  end

  def invite(conn, _params) do
    project = current_project(conn)

    conn
    |> assign(:segments, Keila.Contacts.get_project_segments(project.id))
    |> assign(:invitees, nil)
    |> assign(:selected_segments, [])
    |> put_meta(:title, dgettext("eventletter", "Invite"))
    |> render("invite.html")
  end

  def preview_invite(conn, params) do
    project = current_project(conn)
    segment_ids = List.wrap(params["segment_ids"])
    include_inactive? = params["include_inactive"] == "true"

    invitees =
      Events.preview_invitees(conn.assigns.event, segment_ids, [],
        include_inactive: include_inactive?
      )

    conn
    |> assign(:segments, Keila.Contacts.get_project_segments(project.id))
    |> assign(:invitees, invitees)
    |> assign(:selected_segments, segment_ids)
    |> put_meta(:title, dgettext("eventletter", "Invite"))
    |> render("invite.html")
  end

  def add_participants(conn, params) do
    event = conn.assigns.event
    contact_ids = List.wrap(params["contact_ids"])

    source =
      conn
      |> current_project()
      |> then(&Keila.Contacts.get_project_segments(&1.id))
      |> Enum.filter(&(&1.id in List.wrap(params["segment_ids"])))
      |> Enum.map_join(", ", & &1.name)

    case Events.add_participants(event, contact_ids, actor(conn),
           source: if(source != "", do: source)
         ) do
      {:ok, count} ->
        conn
        |> put_flash(
          :info,
          dngettext("eventletter", "%{count} contact added.", "%{count} contacts added.", count)
        )
        |> redirect(to: show_path(conn, event))

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: show_path(conn, event))
    end
  end

  def send_invitations(conn, params) do
    event = conn.assigns.event

    with_send_check(conn, :invitation, params, fn ->
      do_send_invitations(conn, event)
    end)
  end

  defp do_send_invitations(conn, event) do
    case Events.send_invitations(event, actor(conn)) do
      {:ok, count} ->
        conn
        |> put_flash(
          :info,
          dngettext(
            "eventletter",
            "%{count} invitation is being sent.",
            "%{count} invitations are being sent.",
            count
          )
        )
        |> redirect(to: show_path(conn, event))

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: show_path(conn, event))
    end
  end

  def send_updates(conn, params) do
    event = conn.assigns.event

    with_send_check(conn, :update, params, fn ->
      do_send_updates(conn, event)
    end)
  end

  def remind_now(conn, params) do
    event = conn.assigns.event

    with_send_check(conn, :reminder, params, fn ->
      case Events.remind_now(event, actor(conn)) do
        {:ok, count} ->
          conn
          |> put_flash(
            :info,
            dngettext(
              "eventletter",
              "%{count} reminder is being sent.",
              "%{count} reminders are being sent.",
              count
            )
          )
          |> redirect(to: show_path(conn, event))

        {:error, reason} ->
          conn
          |> put_flash(:error, EventView.error_message(reason))
          |> redirect(to: show_path(conn, event))
      end
    end)
  end

  defp do_send_updates(conn, event) do
    case Events.send_updates(event, actor(conn)) do
      {:ok, count} ->
        conn
        |> put_flash(
          :info,
          dngettext(
            "eventletter",
            "%{count} update is being sent.",
            "%{count} updates are being sent.",
            count
          )
        )
        |> redirect(to: show_path(conn, event))

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: show_path(conn, event))
    end
  end

  def cancel(conn, _params) do
    conn
    |> assign(:counts, Events.counts(conn.assigns.event))
    |> put_meta(:title, dgettext("eventletter", "Cancel event"))
    |> render("cancel.html")
  end

  def post_cancel(conn, params) do
    event = conn.assigns.event
    notify? = params["notify"] == "true"

    case Events.cancel_event(event, actor(conn), notify: notify?) do
      {:ok, _} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "The event has been cancelled."))
        |> redirect(to: show_path(conn, event))

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: show_path(conn, event))
    end
  end

  def archive(conn, _params) do
    event = conn.assigns.event
    {:ok, _} = Events.archive_event(event, actor(conn))

    conn
    |> put_flash(:info, dgettext("eventletter", "The event has been archived."))
    |> redirect(to: index_path(conn))
  end

  def duplicate(conn, _params) do
    {:ok, copy} = Events.duplicate_event(conn.assigns.event)

    conn
    |> put_flash(:info, dgettext("eventletter", "Copy created. Check the date before inviting."))
    |> redirect(to: Routes.event_path(conn, :edit, current_project(conn).id, copy.id))
  end

  def delete(conn, _params) do
    event = conn.assigns.event

    case Events.delete_event(event) do
      {:ok, _} ->
        redirect(conn, to: index_path(conn))

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: show_path(conn, event))
    end
  end

  def reply(conn, %{"participant_id" => participant_id, "reply" => action})
      when action in ["accept", "decline", "maybe"] do
    event = conn.assigns.event

    with %{} = participant <- Events.get_event_participant(event, participant_id),
         {:ok, _} <-
           Events.reply(participant, String.to_existing_atom(action), actor: actor(conn)) do
      conn
      |> put_flash(:info, dgettext("eventletter", "Reply saved."))
      |> redirect(to: show_path(conn, event, :participants))
    else
      nil ->
        raise KeilaWeb.NotFoundError

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: show_path(conn, event))
    end
  end

  def open_registration(conn, _params) do
    event = conn.assigns.event

    case Events.open_registration(event, actor(conn)) do
      {:ok, event} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "The registration is open."))
        |> redirect(to: show_path(conn, event))

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: show_path(conn, event))
    end
  end

  def remove_participant(conn, %{"participant_id" => participant_id}) do
    event = conn.assigns.event

    case Events.get_event_participant(event, participant_id) do
      nil ->
        raise KeilaWeb.NotFoundError

      participant ->
        {:ok, _} = Events.remove_participant(participant, actor(conn))

        conn
        |> put_flash(:info, dgettext("eventletter", "Participant removed."))
        |> redirect(to: show_path(conn, event, :participants))
    end
  end

  def mark_delivery(conn, %{"participant_id" => participant_id} = params) do
    event = conn.assigns.event

    case Events.get_event_participant(event, participant_id) do
      nil ->
        raise KeilaWeb.NotFoundError

      participant ->
        failed? = params["failed"] == "true"
        {:ok, _} = Events.set_delivery_failed(participant, failed?, actor(conn))

        conn
        |> put_flash(
          :info,
          if(failed?,
            do: dgettext("eventletter", "Marked: the email did not arrive."),
            else: dgettext("eventletter", "The mark was removed.")
          )
        )
        |> redirect(to: show_path(conn, event, :participants))
    end
  end

  def revoke_link(conn, %{"participant_id" => participant_id}) do
    event = conn.assigns.event

    case Events.get_event_participant(event, participant_id) do
      nil ->
        raise KeilaWeb.NotFoundError

      participant ->
        {:ok, _} = Events.revoke_reply_link(participant, actor(conn))

        conn
        |> put_flash(
          :info,
          dgettext(
            "eventletter",
            "The old link no longer works. The next email contains a new link."
          )
        )
        |> redirect(to: show_path(conn, event, :participants))
    end
  end

  def export(conn, params) do
    event = conn.assigns.event
    back = show_path(conn, event, :participants)

    KeilaWeb.ListExport.run(conn, params, back, "event_participants", event.id, fn conn ->
      sheets = [{dgettext("eventletter", "Participants"), Events.participants_table(event)}]

      KeilaWeb.TableDownload.send_table(
        conn,
        params["format"],
        "participants_#{event.id}",
        sheets
      )
    end)
  end

  def add_attachment(conn, %{"attachment" => %Plug.Upload{} = upload}) do
    event = conn.assigns.event

    case Events.add_attachment(
           event,
           %{path: upload.path, filename: upload.filename},
           actor(conn)
         ) do
      {:ok, attachment} ->
        put_flash(
          conn,
          :info,
          dgettext("eventletter", "%{file} was added.", file: attachment.filename)
        )

      {:error, reason} ->
        put_flash(conn, :error, attachment_error(reason))
    end
    |> redirect(to: show_path(conn, event, :files))
  end

  def add_attachment(conn, _params) do
    event = conn.assigns.event

    conn
    |> put_flash(:error, dgettext("eventletter", "Please choose a PDF file."))
    |> redirect(to: show_path(conn, event, :files))
  end

  def attachment(conn, %{"file_id" => file_id}) do
    event = conn.assigns.event

    case Events.get_event_attachment(event, file_id) do
      nil ->
        conn |> put_status(404) |> text("Not found")

      attachment ->
        KeilaWeb.PrivateFile.send_download(conn, attachment)
    end
  end

  def delete_attachment(conn, %{"file_id" => file_id}) do
    event = conn.assigns.event

    with %{} = attachment <- Events.get_event_attachment(event, file_id),
         {:ok, _} <- Events.delete_attachment(event, attachment, actor(conn)) do
      put_flash(conn, :info, dgettext("eventletter", "The file was removed."))
    else
      nil -> conn
      {:error, reason} -> put_flash(conn, :error, attachment_error(reason))
    end
    |> redirect(to: show_path(conn, event, :files))
  end

  def add_reminder(conn, %{"reminder" => params}) do
    event = conn.assigns.event

    conn =
      case Events.Reminders.add_rule(event, params) do
        {:ok, _rule} -> put_flash(conn, :info, dgettext("eventletter", "Reminder added."))
        {:error, _changeset} -> put_flash(conn, :error, EventView.reminder_error())
      end

    redirect(conn, to: show_path(conn, event, :messages))
  end

  def toggle_reminder(conn, %{"rule_id" => rule_id} = params) do
    event = conn.assigns.event
    Events.Reminders.set_enabled(event, rule_id, params["enabled"] == "true")
    redirect(conn, to: show_path(conn, event, :messages))
  end

  def delete_reminder(conn, %{"rule_id" => rule_id}) do
    event = conn.assigns.event
    Events.Reminders.delete_rule(event, rule_id)
    redirect(conn, to: show_path(conn, event, :messages))
  end

  def attendance(conn, _params) do
    event = conn.assigns.event

    conn
    |> assign(:participants, Events.attendance_list(event))
    |> assign(:attendance_counts, Events.attendance_counts(event))
    |> put_meta(:title, dgettext("eventletter", "Attendance") <> ": " <> event.title)
    |> render("attendance.html")
  end

  def attendance_print(conn, _params) do
    event = conn.assigns.event

    conn
    |> assign(:participants, Events.attendance_list(event))
    |> put_root_layout(false)
    |> put_layout(false)
    |> render("attendance_print.html")
  end

  def set_attendance(conn, %{"participant_id" => participant_id} = params) do
    event = conn.assigns.event
    attendance = EventView.parse_attendance(params["attendance"])

    with %Events.Participant{} = participant <-
           Events.get_event_participant(event, participant_id),
         {:ok, _} <- Events.set_attendance(participant, attendance, actor(conn)) do
      redirect(conn, to: attendance_path(conn, event) <> "#p-" <> to_string(participant.id))
    else
      _ ->
        conn
        |> put_flash(:error, dgettext("eventletter", "The attendance could not be saved."))
        |> redirect(to: attendance_path(conn, event))
    end
  end

  defp attendance_path(conn, event),
    do: Routes.event_path(conn, :attendance, current_project(conn).id, event.id)

  defp attachment_error(:not_a_pdf),
    do: dgettext("eventletter", "Only PDF files can be attached.")

  defp attachment_error(:too_large),
    do: dgettext("eventletter", "The files of an event can be at most 10 MB together.")

  defp attachment_error(:too_many_files),
    do: dgettext("eventletter", "An event can have at most 5 files.")

  defp attachment_error(reason), do: KeilaWeb.EventView.error_message(reason)

  defp render_form(conn, changeset, mode) do
    project = current_project(conn)

    conn
    |> assign(:changeset, changeset)
    |> assign(:mode, mode)
    |> assign(:types, Events.get_project_types(project.id))
    |> assign(:senders, Keila.Mailings.get_project_senders(project.id))
    |> assign(:templates, Keila.Templates.get_project_templates(project.id))
    |> put_meta(
      :title,
      if(mode == :new,
        do: dgettext("eventletter", "New event"),
        else: dgettext("eventletter", "Edit event")
      )
    )
    |> render("form.html")
  end

  defp pending_update?(%Event{state: :published} = event) do
    import Ecto.Query

    updated =
      from(n in Keila.Events.Notification,
        where: n.event_id == ^event.id and n.event_version == ^event.version,
        where: n.kind == :update,
        select: n.participant_id
      )

    Keila.Repo.exists?(
      from(n in Keila.Events.Notification,
        join: p in assoc(n, :participant),
        where: n.event_id == ^event.id and n.event_version < ^event.version,
        where: n.kind in [:invitation, :confirmation] and not is_nil(p.contact_id),
        where: p.state not in [:declined, :cancelled_by_organiser],
        where: p.id not in subquery(updated)
      )
    )
  end

  defp pending_update?(_event), do: false

  defp authorize(conn, _opts) do
    case Events.get_project_event(current_project(conn).id, conn.path_params["id"]) do
      nil -> raise KeilaWeb.NotFoundError
      event -> assign(conn, :event, event)
    end
  end

  defp require_admin(conn, _opts) do
    if conn.assigns[:is_admin?], do: conn, else: raise(KeilaWeb.NotFoundError)
  end

  # ADR 0009: the send check runs again on the server; blocking checks stop
  # the sending and warnings must have been confirmed.
  defp with_send_check(conn, kind, params, fun) do
    check = Keila.Events.SendCheck.build(conn.assigns.event, kind)

    if Keila.Events.SendCheck.allowed?(check, params["confirm_warnings"] == "true") do
      fun.()
    else
      event = conn.assigns.event

      conn
      |> put_flash(:error, dgettext("eventletter", "Please go through the check before sending."))
      |> redirect(
        to: Routes.event_send_path(conn, :new, current_project(conn).id, event.id, kind: kind)
      )
    end
  end

  defp actor(conn), do: {:user, conn.assigns.current_user.id}

  defp show_path(conn, event),
    do: Routes.event_path(conn, :show, current_project(conn).id, event.id)

  defp show_path(conn, event, tab),
    do: Routes.event_path(conn, :show, current_project(conn).id, event.id, tab: tab)

  defp index_path(conn), do: Routes.event_path(conn, :index, current_project(conn).id)
  defp current_project(conn), do: conn.assigns.current_project
end
