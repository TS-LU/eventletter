defmodule KeilaWeb.EventView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  alias Keila.Events.{Emails, Event}

  @local_fields ~w(starts_at ends_at reply_deadline change_deadline)

  @doc """
  Converts the `*_local` form fields (`datetime-local` inputs, interpreted in
  the event's time zone) to UTC datetimes.
  """
  def parse_local_times(params) do
    tz = params["time_zone"] || "Europe/Luxembourg"
    all_day? = params["all_day"] in ["true", "on"]

    @local_fields
    |> Enum.reduce(params, fn field, params ->
      case Map.fetch(params, field <> "_local") do
        {:ok, value} ->
          Map.put(params, field, to_utc(value, tz, all_day? and field in ~w(starts_at ends_at)))

        :error ->
          params
      end
    end)
    |> put_days_before("reply_deadline", tz)
    |> put_days_before("change_deadline", tz)
  end

  # A deadline given as "days before the event" (ADR 0006): the same local
  # time as the start, the given number of days earlier. A date wins.
  defp put_days_before(params, field, tz) do
    with nil <- params[field],
         value when is_binary(value) <- params[field <> "_days"],
         {days, ""} when days >= 0 <- value |> String.trim() |> Integer.parse(),
         %DateTime{} = starts_at <- params["starts_at"],
         {:ok, local} <- DateTime.shift_zone(starts_at, tz),
         naive = local |> DateTime.to_naive() |> NaiveDateTime.add(-days * 86_400, :second),
         {:ok, deadline} <- from_naive(naive, tz) do
      Map.put(params, field, DateTime.shift_zone!(deadline, "Etc/UTC"))
    else
      _ -> params
    end
  end

  @doc """
  Days between a deadline and the start of the event, if the deadline lies a
  whole number of days before the start (same local time). Otherwise `nil`.
  """
  def days_before(%Event{starts_at: %DateTime{} = starts_at, time_zone: tz} = event, field) do
    with %DateTime{} = deadline <- Map.get(event, field),
         {:ok, local_start} <- DateTime.shift_zone(starts_at, tz),
         {:ok, local_deadline} <- DateTime.shift_zone(deadline, tz),
         true <- DateTime.to_time(local_start) == DateTime.to_time(local_deadline),
         days when days >= 0 <-
           Date.diff(DateTime.to_date(local_start), DateTime.to_date(local_deadline)) do
      days
    else
      _ -> nil
    end
  end

  def days_before(_event, _field), do: nil

  @doc "Date input of a deadline; empty when the deadline is shown as days before."
  def deadline_local_value(changeset, field) do
    if days_value(changeset, field), do: nil, else: local_value(changeset, field)
  end

  @doc "Value for the \"days before\" input of a deadline in the form."
  def days_value(changeset, field) do
    case Ecto.Changeset.get_change(changeset, field) do
      nil -> changeset |> Ecto.Changeset.apply_changes() |> days_before(field)
      _changed -> nil
    end
  end

  @doc "A deadline as shown on the event page, with the days before the start."
  def format_deadline(%Event{} = event, field) do
    case Map.get(event, field) do
      nil ->
        nil

      deadline ->
        formatted = Emails.format_datetime(deadline, event.time_zone)

        case days_before(event, field) do
          nil ->
            formatted

          days ->
            dngettext(
              "eventletter",
              "%{date} (1 day before)",
              "%{date} (%{count} days before)",
              days,
              date: formatted
            )
        end
    end
  end

  defp to_utc(value, tz, all_day?), do: local_to_utc(value, tz, all_day?)

  @doc """
  Converts a local `datetime-local` (or, for all-day values, `date`) input in
  the time zone `tz` to UTC. Invalid values are returned unchanged so the
  changeset reports them. Shared with date polls.
  """
  def local_to_utc(value, _tz, _all_day) when value in [nil, ""], do: nil

  def local_to_utc(value, tz, all_day?) do
    value = if all_day? and String.length(value) == 10, do: value <> "T00:00", else: value
    value = if String.length(value) == 16, do: value <> ":00", else: value

    with {:ok, naive} <- NaiveDateTime.from_iso8601(value),
         {:ok, local} <- from_naive(naive, tz) do
      DateTime.shift_zone!(local, "Etc/UTC")
    else
      _ -> value
    end
  end

  defp from_naive(naive, tz) do
    case DateTime.from_naive(naive, tz) do
      {:ok, dt} -> {:ok, dt}
      {:ambiguous, first, _second} -> {:ok, first}
      {:gap, _before, after_gap} -> {:ok, after_gap}
      error -> error
    end
  end

  @doc "Value for a `datetime-local` input in the event's time zone."
  def local_value(changeset, field) do
    tz = Ecto.Changeset.get_field(changeset, :time_zone) || "Europe/Luxembourg"

    case Ecto.Changeset.get_field(changeset, field) do
      %DateTime{} = dt ->
        case DateTime.shift_zone(dt, tz) do
          {:ok, local} ->
            local |> DateTime.to_naive() |> NaiveDateTime.to_iso8601() |> String.slice(0, 16)

          _ ->
            nil
        end

      _ ->
        nil
    end
  end

  def format_when(%Event{} = event), do: Emails.format_when(event)

  def reply_mode_options do
    [
      {dgettext("eventletter", "Opt-in: invited people reply if they come"), "opt_in"},
      {dgettext(
         "eventletter",
         "Opt-out: everyone is planned, people decline if they cannot come"
       ), "opt_out"},
      {dgettext("eventletter", "Explicit: everyone is asked to accept or decline"), "explicit"},
      {dgettext("eventletter", "Information only: no reply"), "info"}
    ]
  end

  def reply_mode_label(:opt_in), do: dgettext("eventletter", "Opt-in")
  def reply_mode_label(:opt_out), do: dgettext("eventletter", "Opt-out")
  def reply_mode_label(:explicit), do: dgettext("eventletter", "Explicit reply")
  def reply_mode_label(:info), do: dgettext("eventletter", "Information only")
  def reply_mode_label(:open), do: dgettext("eventletter", "Open registration")

  # Nothing for a new event that has not chosen a number of guests.
  def guests_value(form, %{data: %{id: nil}}) do
    case Phoenix.HTML.Form.input_value(form, :max_guests) do
      0 -> if form.params["max_guests"] == "0", do: "0", else: ""
      value -> value
    end
  end

  def guests_value(form, _changeset), do: Phoenix.HTML.Form.input_value(form, :max_guests)

  # A public event can be published for registration without any invitation.
  def state_label(%{state: :published, invitations_sent_at: nil}),
    do: dgettext("eventletter", "Published")

  def state_label(%{state: state}), do: state_label(state)
  def state_label(:draft), do: dgettext("eventletter", "Draft")
  def state_label(:published), do: dgettext("eventletter", "Invitations sent")
  def state_label(:cancelled), do: dgettext("eventletter", "Cancelled")
  def state_label(:archived), do: dgettext("eventletter", "Archived")

  def reply_label(:pending), do: dgettext("eventletter", "No reply")
  def reply_label(:planned), do: dgettext("eventletter", "Planned")
  def reply_label(:accepted), do: dgettext("eventletter", "Accepted")
  def reply_label(:declined), do: dgettext("eventletter", "Declined")
  def reply_label(:maybe), do: dgettext("eventletter", "Maybe")
  def reply_label(:waitlisted), do: dgettext("eventletter", "Waiting list")
  def reply_label(:cancelled_by_organiser), do: dgettext("eventletter", "Removed")

  def replied_by_label(:self), do: dgettext("eventletter", "by the participant")
  def replied_by_label(:organiser), do: dgettext("eventletter", "by an organiser")
  def replied_by_label(:system), do: dgettext("eventletter", "automatically")
  def replied_by_label(_), do: ""

  def language_options do
    [
      {dgettext("eventletter", "Default (English)"), ""},
      {"Deutsch", "de"},
      {"English", "en"},
      {"Français", "fr"},
      {"Lëtzebuergesch", "lb"}
    ]
  end

  def time_zone_options(changeset) do
    current = Ecto.Changeset.get_field(changeset, :time_zone)
    zones = time_zone_options()
    if is_binary(current) and current not in zones, do: zones ++ [current], else: zones
  end

  def time_zone_options do
    [
      "Europe/Luxembourg",
      "Europe/Berlin",
      "Europe/Brussels",
      "Europe/Paris",
      "Europe/Amsterdam",
      "Europe/Zurich",
      "Europe/London",
      "Etc/UTC"
    ]
  end

  def sender_options(senders) do
    [{dgettext("eventletter", "Choose a sender"), ""} | Enum.map(senders, &{&1.name, &1.id})]
  end

  def template_options(templates) do
    html_templates = Enum.filter(templates, &(&1.type == :html))
    [{dgettext("eventletter", "No template"), ""} | Enum.map(html_templates, &{&1.name, &1.id})]
  end

  def type_options(types) do
    [{dgettext("eventletter", "No type"), ""} | Enum.map(types, &{&1.name, &1.id})]
  end

  def contact_name(nil), do: dgettext("eventletter", "Deleted contact")

  def contact_name(contact) do
    case String.trim("#{contact.first_name} #{contact.last_name}") do
      "" -> contact.email
      name -> name
    end
  end

  def expected_label(%Event{reply_mode: :opt_out}),
    do: dgettext("eventletter", "Expected (planned or accepted)")

  def expected_label(_event), do: dgettext("eventletter", "Expected (accepted)")

  @doc """
  The reply state to filter the participant list by (ADR 0009), if it is
  one of the states shown for this event.
  """
  def parse_filter(%Event{} = event, value) when is_binary(value) do
    Enum.find(visible_states(event), &(to_string(&1) == value))
  end

  def parse_filter(_event, _value), do: nil

  @doc "Filters participants by reply state and by a part of name or email."
  def filter_participants(participants, filter, query) do
    query = String.downcase(query || "")

    Enum.filter(participants, fn participant ->
      (is_nil(filter) or participant.state == filter) and
        (query == "" or String.contains?(search_text(participant), query))
    end)
  end

  defp search_text(%{contact: nil}), do: ""

  defp search_text(%{contact: contact}) do
    [contact.first_name, contact.last_name, contact.email]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
    |> String.downcase()
  end

  def visible_states(%Event{waitlist_enabled: true, reply_mode: mode} = event)
      when mode != :info do
    visible_states(%{event | waitlist_enabled: false}) ++ [:waitlisted]
  end

  def visible_states(%Event{reply_mode: :opt_out}), do: [:planned, :accepted, :declined]

  def visible_states(%Event{reply_mode: :explicit, allow_maybe: true}),
    do: [:pending, :accepted, :maybe, :declined]

  def visible_states(%Event{reply_mode: :info}), do: [:pending]
  def visible_states(_event), do: [:pending, :accepted, :declined]

  def error_message(:event_closed),
    do: dgettext("eventletter", "This event is cancelled or archived.")

  def error_message(:no_sender),
    do: dgettext("eventletter", "Please choose a sender for this event first.")

  def error_message(:privacy_not_ready),
    do:
      dgettext(
        "eventletter",
        "Before registration can open, the project settings (tab Privacy) must name who is responsible for the data and the supervisory authority, and the purpose of the organisation must be answered."
      )

  def error_message(:capacity_exceeded),
    do:
      dgettext(
        "eventletter",
        "Opt-out events with a capacity cannot have more invitations than places."
      )

  def error_message(:series_source),
    do:
      dgettext(
        "eventletter",
        "Skip this date or choose another series template before deleting it."
      )

  def error_message(:invitations_sent),
    do:
      dgettext(
        "eventletter",
        "Events with sent invitations cannot be deleted. Cancel or archive them instead."
      )

  def error_message(:full), do: dgettext("eventletter", "The event is full.")

  def error_message(:invalid_action),
    do: dgettext("eventletter", "This reply is not possible for this event.")

  def error_message(:no_reply_possible),
    do: dgettext("eventletter", "Information events take no replies.")

  def error_message(:removed), do: dgettext("eventletter", "This participant has been removed.")
  def error_message(:not_supported), do: dgettext("eventletter", "This is not supported yet.")
  def error_message(_), do: dgettext("eventletter", "The action could not be completed.")

  def can_edit?(%Event{state: state}), do: state in [:draft, :published]

  @list_states [:draft, :published, :cancelled, :archived]

  @doc """
  Filters of the event list from the query parameters. Type and series are
  only taken when they belong to the project (`types`, `series`); other values
  are ignored.
  """
  def list_filters(params, types, series) do
    period =
      case params["period"] do
        "past" -> :past
        "all" -> :all
        _ -> :upcoming
      end

    type = Enum.find(types, &(to_string(&1.id) == params["type"]))

    series_id =
      Enum.find_value(series, fn {_label, id} ->
        if to_string(id) == params["series"], do: id
      end)

    state = Enum.find(@list_states, &(to_string(&1) == params["state"]))
    query = String.trim(params["q"] || "") |> String.slice(0, 100)

    %{
      period: period,
      type: type,
      series_id: series_id,
      state: state,
      query: query,
      active?: not is_nil(type) or not is_nil(series_id) or not is_nil(state) or query != ""
    }
  end

  @doc "States offered in the filter of the event list."
  def list_states, do: @list_states

  @doc """
  Groups events by the month of their start in their own time zone, keeping
  the order of the list: `[{"December 2026", [event, ...]}, ...]`.
  """
  def group_by_month(events) do
    events
    |> Enum.chunk_by(&month_key/1)
    |> Enum.map(fn [first | _] = group ->
      {year, month} = month_key(first)
      {KeilaWeb.PublicPollView.month_name(month) <> " #{year}", group}
    end)
  end

  defp month_key(%Event{starts_at: starts_at, time_zone: tz}) do
    local =
      case DateTime.shift_zone(starts_at, tz || "Etc/UTC") do
        {:ok, local} -> local
        _ -> starts_at
      end

    {local.year, local.month}
  end

  @tabs [:overview, :participants, :messages, :files, :history]

  @doc "Tabs of the event page, in order."
  def tabs, do: @tabs

  @doc """
  The tab of the event page to show. An unknown `tab` falls back to the
  default: the participants once invitations went out, or when the list is
  searched or filtered; the overview before that.
  """
  def tab(%Event{} = event, params) do
    requested = Enum.find(@tabs, &(to_string(&1) == params["tab"]))

    cond do
      requested -> requested
      Enum.any?(["filter", "q", "delivery"], &(params[&1] not in [nil, ""])) -> :participants
      event.invitations_sent_at -> :participants
      true -> :overview
    end
  end

  def tab_label(:overview), do: dgettext("eventletter", "Overview")
  def tab_label(:participants), do: dgettext("eventletter", "Participants")
  def tab_label(:messages), do: dgettext("eventletter", "Messages")
  def tab_label(:files), do: dgettext("eventletter", "Files")
  def tab_label(:history), do: dgettext("eventletter", "History")

  @doc "Number shown after a tab label, if any."
  def tab_count(:participants, assigns), do: " (#{assigns.counts.total})"
  def tab_count(:messages, %{messages: [_ | _] = messages}), do: " (#{length(messages)})"
  def tab_count(:files, %{attachments: [_ | _] = files}), do: " (#{length(files)})"
  def tab_count(_tab, _assigns), do: ""

  @doc """
  The one main action of the event page for its state: send the invitations
  of a draft, send an update after a change, remind before the start, take
  the attendance after the start. `nil` for cancelled and archived events.
  """
  def main_action(%Event{} = event, pending_update?, now \\ DateTime.utc_now()) do
    started? = event.starts_at && DateTime.compare(event.starts_at, now) != :gt

    cond do
      not can_edit?(event) -> nil
      is_nil(event.invitations_sent_at) -> :send_invitations
      pending_update? -> :send_update
      started? -> :attendance
      event.state == :published -> :remind
      true -> nil
    end
  end

  def format_size(bytes) when bytes < 1_000_000, do: "#{max(div(bytes, 1000), 1)} KB"

  def format_size(bytes),
    do: :erlang.float_to_binary(bytes / 1_000_000, decimals: 1) <> " MB"

  def expected_count(counts), do: counts.expected

  # ---------------------------------------------------------------------------
  # Reminders (ADR 0006)
  # ---------------------------------------------------------------------------

  def reminder_kind_options do
    [
      {dgettext("eventletter", "the start of the event"), "before_event"},
      {dgettext("eventletter", "the reply deadline"), "before_deadline"}
    ]
  end

  @doc "Describes a reminder rule, for example \"48 hours before the start\"."
  def reminder_label(%Keila.Events.ReminderRule{} = rule) do
    base =
      case rule.kind do
        :before_event ->
          dngettext(
            "eventletter",
            "1 hour before the start",
            "%{count} hours before the start",
            rule.offset_hours
          )

        :before_deadline ->
          dngettext(
            "eventletter",
            "1 hour before the reply deadline",
            "%{count} hours before the reply deadline",
            rule.offset_hours
          )
      end

    if rule.only_open,
      do: base <> ", " <> dgettext("eventletter", "only people without a reply"),
      else: base
  end

  @doc "Due time and recipients of a planned reminder."
  def planned_label(%{rule: rule, due_at: due_at, recipients: recipients, sent: sent}, event) do
    cond do
      not rule.enabled ->
        dgettext("eventletter", "Switched off")

      is_nil(due_at) ->
        dgettext("eventletter", "Not sent: the event has no reply deadline")

      sent > 0 ->
        dngettext("eventletter", "Sent to 1 person", "Sent to %{count} people", sent)

      true ->
        dgettext("eventletter", "%{date}, currently %{count} recipients",
          date: Emails.format_datetime(due_at, event.time_zone),
          count: recipients
        )
    end
  end

  def reminder_error,
    do:
      dgettext("eventletter", "The reminder could not be added. Enter between 1 and 8760 hours.")

  @doc "Assigns for the reminders section of an event."
  def event_reminder_assigns(conn, event, items) do
    project_id = event.project_id

    %{
      items: items,
      event: event,
      editable?: can_edit?(event) and KeilaWeb.EventletterPermissions.may?(conn, :manage),
      add_path: Routes.event_path(conn, :add_reminder, project_id, event.id),
      delete_path: &Routes.event_path(conn, :delete_reminder, project_id, event.id, &1.id),
      toggle_path:
        if(KeilaWeb.EventletterPermissions.may?(conn, :manage),
          do: &Routes.event_path(conn, :toggle_reminder, project_id, event.id, &1.id)
        )
    }
  end

  @doc "Assigns for the reminders section of an event type."
  def type_reminder_assigns(conn, type, rules) do
    %{
      items: Enum.map(rules, &%{rule: &1}),
      event: nil,
      editable?: true,
      add_path: Routes.event_type_path(conn, :add_reminder, type.project_id, type.id),
      delete_path:
        &Routes.event_type_path(conn, :delete_reminder, type.project_id, type.id, &1.id),
      toggle_path: nil
    }
  end

  # ---------------------------------------------------------------------------
  # Attendance (ADR 0006)
  # ---------------------------------------------------------------------------

  @doc "One line of the change history in the interface language."
  def audit_text(%{action: action, old_state: old, new_state: new}) do
    case action do
      "event_updated" ->
        dgettext("eventletter", "Event changed")

      "created_from_template" ->
        dgettext("eventletter", "Created from template: %{name}", name: new)

      "event_cancelled" ->
        dgettext("eventletter", "Event cancelled")

      "event_archived" ->
        dgettext("eventletter", "Event archived")

      "participants_added" when is_binary(old) ->
        dgettext("eventletter", "Invitees added: %{count} (%{source})", count: new, source: old)

      "participants_added" ->
        dgettext("eventletter", "Invitees added: %{count}", count: new)

      "link_revoked" ->
        dgettext("eventletter", "Personal link revoked")

      "delivery_failed_marked" ->
        dgettext("eventletter", "Marked: email did not arrive")

      "delivery_failed_cleared" ->
        dgettext("eventletter", "Mark \"email did not arrive\" removed")

      "invitations_sent" ->
        dgettext("eventletter", "Invitations sent: %{count}", count: new)

      "updates_sent" ->
        dgettext("eventletter", "Updates sent: %{count}", count: new)

      "message_sent" ->
        dgettext("eventletter", "Message sent (%{group}): %{count}",
          group: message_group_label(old),
          count: new
        )

      "reminders_sent" ->
        dgettext("eventletter", "Reminders sent by hand: %{count}", count: new)

      "attachment_added" ->
        dgettext("eventletter", "File added: %{file}", file: new)

      "attachment_removed" ->
        dgettext("eventletter", "File removed: %{file}", file: old)

      "reply_changed" ->
        dgettext("eventletter", "Reply") <> ": " <> state_change(old, new, &reply_text/1)

      "attendance" ->
        dgettext("eventletter", "Attendance") <>
          ": " <> state_change(old, new, &attendance_text/1)

      other ->
        other
    end
  end

  defp state_change(old, new, fun) do
    if old in [nil, ""], do: fun.(new), else: fun.(old) <> " → " <> fun.(new)
  end

  defp reply_text(value) do
    atom =
      Enum.find(
        [:pending, :planned, :accepted, :declined, :maybe, :waitlisted],
        &(to_string(&1) == value)
      )

    if atom, do: reply_label(atom), else: to_string(value)
  end

  defp attendance_text(value) do
    atom = Enum.find([:present, :absent, :excused], &(to_string(&1) == value))
    attendance_label(atom)
  end

  @doc "Who made a change in the change history."
  def actor_text(:user), do: dgettext("eventletter", "by an organiser")
  def actor_text(:participant), do: dgettext("eventletter", "by the participant")
  def actor_text(:system), do: dgettext("eventletter", "automatically")
  def actor_text(other), do: to_string(other)

  def attendance_label(:present), do: dgettext("eventletter", "Present")
  def attendance_label(:absent), do: dgettext("eventletter", "Absent")
  def attendance_label(:excused), do: dgettext("eventletter", "Excused")
  def attendance_label(nil), do: dgettext("eventletter", "Not marked")

  @doc """
  Whether somebody is planned for the event. An event that only informs asks
  for no reply, so everybody on its list is.
  """
  def planned?(%Event{reply_mode: :info}, participant), do: participant.state != :declined

  def planned?(%Event{reply_mode: mode}, participant),
    do: participant.state in Keila.Events.expected_states(mode)

  @doc "Whether the attendance of somebody planned is still to be recorded."
  def still_to_record?(event, participant),
    do: is_nil(participant.attendance) and planned?(event, participant)

  def parse_attendance("present"), do: :present
  def parse_attendance("absent"), do: :absent
  def parse_attendance("excused"), do: :excused
  def parse_attendance("clear"), do: nil
  def parse_attendance(_other), do: :invalid

  def participant_name(%Keila.Events.Participant{contact: contact}) do
    case String.trim("#{contact.first_name} #{contact.last_name}") do
      "" -> contact.email
      name -> name
    end
  end

  defp message_group_label(group) do
    Keila.Events.EventMessage.groups()
    |> Enum.find(&(to_string(&1) == group))
    |> case do
      nil -> group
      group -> KeilaWeb.EventMessageView.group_label(group)
    end
  end
end
