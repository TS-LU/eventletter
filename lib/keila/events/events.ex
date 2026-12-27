defmodule Keila.Events do
  @moduledoc """
  Context for events with invitations and replies (ADR 0002).

  Organisers create events in a project, invite contacts and send invitations
  through Keila's senders. Invited people reply through a personal link that
  needs no account. All reply state changes go through `reply/3`.
  """

  use Keila.Repo
  import Ecto.Query

  alias Keila.Events.Answers
  alias Keila.Contacts.Contact
  alias Keila.Mailings.MessageAttachment
  alias Keila.Events.{Attachment, AuditEntry, Event, EventType, Notification, Participant}

  @type actor :: :participant | :system | {:user, term()}

  # Reply states that count as "expected to attend", per reply mode.
  @expected_states %{
    opt_in: [:accepted],
    opt_out: [:planned, :accepted],
    explicit: [:accepted],
    open: [:accepted],
    info: []
  }

  # ---------------------------------------------------------------------------
  # Event types
  # ---------------------------------------------------------------------------

  @spec get_project_types(Keila.Projects.Project.id()) :: [EventType.t()]
  def get_project_types(project_id) do
    from(t in EventType, where: t.project_id == ^project_id, order_by: t.name)
    |> Repo.all()
  end

  @spec get_project_type(Keila.Projects.Project.id(), EventType.id()) :: EventType.t() | nil
  def get_project_type(project_id, id) do
    Repo.get_by(EventType, project_id: project_id, id: id)
  end

  @spec create_type(Keila.Projects.Project.id(), map()) ::
          {:ok, EventType.t()} | {:error, Ecto.Changeset.t()}
  def create_type(project_id, params) do
    params
    |> stringify()
    |> Map.put("project_id", project_id)
    |> EventType.changeset()
    |> Repo.insert()
  end

  @spec update_type(EventType.t(), map()) :: {:ok, EventType.t()} | {:error, Ecto.Changeset.t()}
  def update_type(%EventType{} = type, params) do
    type |> EventType.update_changeset(params) |> Repo.update()
  end

  @spec delete_type(EventType.t()) :: {:ok, EventType.t()} | {:error, Ecto.Changeset.t()}
  def delete_type(%EventType{} = type), do: Repo.delete(type)

  # ---------------------------------------------------------------------------
  # Events
  # ---------------------------------------------------------------------------

  # Match Event.ended?/2. Both stored timestamps are UTC without a zone.
  defmacrop effective_end(event) do
    quote do
      fragment(
        "COALESCE(?, (((? AT TIME ZONE 'UTC' AT TIME ZONE ?)::date + TIME '23:59:59') AT TIME ZONE ?) AT TIME ZONE 'UTC')",
        unquote(event).ends_at,
        unquote(event).starts_at,
        unquote(event).time_zone,
        unquote(event).time_zone
      )
    end
  end

  @doc """
  Lists the events of a project. Options:

  - `:period` – `:upcoming` (default), `:past` or `:all`
  - `:include_archived` – include archived events (default `false`)
  """
  @spec get_project_events(Keila.Projects.Project.id(), keyword()) :: [Event.t()]
  def get_project_events(project_id, opts \\ []) do
    now = DateTime.utc_now()
    period = Keyword.get(opts, :period, :upcoming)

    states = Keyword.get(opts, :states, [])

    query =
      from(e in Event, where: e.project_id == ^project_id)
      |> then(fn q ->
        if Keyword.get(opts, :include_archived, false) or :archived in states,
          do: q,
          else: where(q, [e], e.state != :archived)
      end)
      |> filter_events(opts)
      |> preload(:type)

    case period do
      :upcoming -> query |> by_period(:upcoming, now) |> order_by([e], asc: e.starts_at)
      :past -> query |> by_period(:past, now) |> order_by([e], desc: e.starts_at)
      :all -> order_by(query, [e], desc: e.starts_at)
    end
    |> Repo.all()
  end

  @doc """
  Narrows a query of events to those that are not over at `now` (`:upcoming`)
  or are over (`:past`).
  """
  @spec by_period(Ecto.Queryable.t(), :upcoming | :past, DateTime.t()) :: Ecto.Query.t()
  def by_period(queryable, :upcoming, now),
    do: where(queryable, [e], effective_end(e) >= type(^now, :utc_datetime_usec))

  def by_period(queryable, :past, now),
    do: where(queryable, [e], effective_end(e) < type(^now, :utc_datetime_usec))

  # Filters of the event list. Type and series ids must already be checked
  # against the project by the caller.
  defp filter_events(query, opts) do
    Enum.reduce(opts, query, fn
      {:type_id, id}, q when not is_nil(id) ->
        where(q, [e], e.type_id == ^id)

      {:series_id, id}, q when not is_nil(id) ->
        where(q, [e], e.series_id == ^id)

      {:states, [_ | _] = states}, q ->
        where(q, [e], e.state in ^states)

      {:query, text}, q when is_binary(text) and text != "" ->
        where(q, [e], ilike(e.title, ^"%#{escape_like(text)}%"))

      _other, q ->
        q
    end)
  end

  defp escape_like(text), do: String.replace(text, ~r/([\\%_])/, "\\\\\\1")

  @doc """
  The series of a project that still have events, as `{label, id}` with the
  title and date of their first event, for the filter of the event list.
  """
  @spec project_series_options(Keila.Projects.Project.id()) :: [{String.t(), term()}]
  def project_series_options(project_id) do
    from(e in Event,
      where: e.project_id == ^project_id and not is_nil(e.series_id),
      order_by: [asc: e.starts_at],
      select: {e.series_id, e.title, e.starts_at, e.time_zone}
    )
    |> Repo.all()
    |> Enum.uniq_by(&elem(&1, 0))
    |> Enum.map(fn {id, title, starts_at, tz} ->
      date =
        case DateTime.shift_zone(starts_at, tz || "Etc/UTC") do
          {:ok, local} -> local
          _ -> starts_at
        end

      {"#{title} (#{Calendar.strftime(date, "%d.%m.%Y")})", id}
    end)
  end

  @doc """
  Counts the events of a project that have not ended yet, without cancelled
  and archived events.
  """
  @spec count_upcoming_events(Keila.Projects.Project.id(), DateTime.t()) :: non_neg_integer()
  def count_upcoming_events(project_id, now \\ DateTime.utc_now()) do
    from(e in Event,
      where: e.project_id == ^project_id,
      where: e.state not in [:cancelled, :archived],
      where: effective_end(e) >= type(^now, :utc_datetime_usec)
    )
    |> Repo.aggregate(:count)
  end

  @doc """
  Returns the event of a project that starts next, or is running, or `nil`.
  Cancelled and archived events are left out.
  """
  @spec get_next_event(Keila.Projects.Project.id(), DateTime.t()) :: Event.t() | nil
  def get_next_event(project_id, now \\ DateTime.utc_now()) do
    from(e in next_event_candidates(now), where: e.project_id == ^project_id, limit: 1)
    |> Repo.one()
  end

  @doc """
  The published events of a project that are on today in their own time zone:
  those that start today and have not ended, and those still running since an
  earlier day. An event without an end lasts until the end of its start day.
  Sorted by start.
  """
  @spec list_events_today(Keila.Projects.Project.id(), DateTime.t()) :: [Event.t()]
  def list_events_today(project_id, now \\ DateTime.utc_now()) do
    now = DateTime.truncate(now, :second)

    from(e in Event,
      where: e.project_id == ^project_id and e.state == :published,
      # This only narrows the rows; what is "today" depends on the time zone.
      where: e.starts_at <= ^DateTime.add(now, 1, :day),
      where:
        e.starts_at >= ^DateTime.add(now, -2, :day) or e.ends_at >= ^DateTime.add(now, -1, :day),
      order_by: [asc: e.starts_at, asc: e.id]
    )
    |> Repo.all()
    |> Enum.filter(&on_today?(&1, now))
  end

  defp on_today?(%Event{} = event, now) do
    today = local_date(now, event.time_zone)
    first_day = local_date(event.starts_at, event.time_zone)

    cond do
      Date.compare(first_day, today) == :gt ->
        false

      event.all_day ->
        Date.compare(local_date(event.ends_at || event.starts_at, event.time_zone), today) != :lt

      event.ends_at ->
        DateTime.compare(event.ends_at, now) != :lt

      true ->
        first_day == today
    end
  end

  defp local_date(datetime, time_zone) do
    case DateTime.shift_zone(datetime, time_zone) do
      {:ok, local} -> DateTime.to_date(local)
      {:error, _} -> DateTime.to_date(datetime)
    end
  end

  @doc "The number of people on the list of each of these events."
  @spec list_sizes([Event.t()]) :: %{Event.id() => pos_integer()}
  def list_sizes(events) do
    ids = Enum.map(events, & &1.id)

    from(p in Participant,
      where: p.event_id in ^ids,
      where: not is_nil(p.contact_id) and p.state != :cancelled_by_organiser,
      group_by: p.event_id,
      select: {p.event_id, count(p.id)}
    )
    |> Repo.all()
    |> Map.new()
  end

  @doc "Next or current event per project for the overview."
  def next_events_by_project(project_ids, now) do
    from(e in next_event_candidates(now),
      where: e.project_id in ^project_ids,
      distinct: e.project_id,
      select: {e.project_id, e}
    )
    |> Repo.all()
    |> Map.new()
  end

  defp next_event_candidates(now) do
    from(e in Event,
      where: e.state not in [:cancelled, :archived],
      where: effective_end(e) >= type(^now, :utc_datetime_usec),
      order_by: [asc: e.starts_at, asc: e.id]
    )
  end

  @spec get_project_event(Keila.Projects.Project.id(), Event.id()) :: Event.t() | nil
  def get_project_event(project_id, id) do
    Repo.get_by(Event, project_id: project_id, id: id)
  end

  @spec get_event(Event.id()) :: Event.t() | nil
  def get_event(id), do: Repo.get(Event, id)

  @doc """
  Creates an event. When `type_id` is given, the type's defaults are copied
  into the event unless the params set them explicitly.
  """
  @spec create_event(Keila.Projects.Project.id(), map()) ::
          {:ok, Event.t()} | {:error, Ecto.Changeset.t()}
  def create_event(project_id, params) do
    params = params |> stringify() |> Map.put("project_id", project_id)

    Repo.transaction(fn ->
      params
      |> apply_type_defaults(project_id)
      |> Event.creation_changeset()
      |> Repo.insert()
      |> case do
        {:ok, event} ->
          copy_type_reminders(event)
          event

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  # Reminder rules of the type are copied into the event (ADR 0006).
  defp copy_type_reminders(%Event{type_id: nil}), do: :ok

  defp copy_type_reminders(%Event{} = event) do
    case get_project_type(event.project_id, event.type_id) do
      nil -> :ok
      type -> Keila.Events.Reminders.copy_rules(type, event)
    end
  end

  defp apply_type_defaults(%{"type_id" => type_id} = params, project_id)
       when is_binary(type_id) and type_id != "" do
    case get_project_type(project_id, type_id) do
      nil ->
        params

      type ->
        defaults =
          %{
            "reply_mode" => to_string(type.reply_mode),
            "allow_maybe" => type.allow_maybe,
            "language" => type.language,
            "sender_id" => type.sender_id,
            "template_id" => type.template_id,
            "signatur" => type.signatur
          }
          |> maybe_put_deadline(type, params)

        Map.merge(defaults, params, fn _key, default, value ->
          if value in [nil, ""], do: default, else: value
        end)
    end
  end

  defp apply_type_defaults(params, _project_id), do: params

  # The start comes as a DateTime from the API and as an ISO 8601 string from
  # forms and imports.
  defp maybe_put_deadline(defaults, %EventType{reply_deadline_hours: hours}, params)
       when is_integer(hours) do
    case parse_starts_at(params["starts_at"]) do
      %DateTime{} = starts_at ->
        Map.put(defaults, "reply_deadline", DateTime.add(starts_at, -hours * 3600, :second))

      nil ->
        defaults
    end
  end

  defp maybe_put_deadline(defaults, _type, _params), do: defaults

  defp parse_starts_at(%DateTime{} = starts_at), do: starts_at

  defp parse_starts_at(starts_at) when is_binary(starts_at) do
    case DateTime.from_iso8601(starts_at) do
      {:ok, starts_at, _} -> starts_at
      _ -> nil
    end
  end

  defp parse_starts_at(_), do: nil

  @doc """
  Updates an event. Changes to time, place or title increase the event
  version. Participants are only notified when the organiser calls
  `send_updates/2`.
  """
  @spec update_event(Event.t(), map(), actor()) :: {:ok, Event.t()} | {:error, term()}
  def update_event(%Event{} = event, params, actor) do
    params = stringify(params)

    # The row is locked and read again, so parallel changes do not work on an
    # old version or change an event that was cancelled in the meantime.
    Repo.transaction(fn ->
      event = lock_event!(event)

      if event.state in [:cancelled, :archived], do: Repo.rollback(:event_closed)

      changeset = Event.update_changeset(event, params)

      with {:ok, updated} <- Repo.update(changeset) do
        sync_initial_states(event, updated)
        Answers.forget(updated, dropped_questions(event, updated))

        if Answers.guest_names?(event) and not Answers.guest_names?(updated),
          do: Answers.forget_guest_names(updated)

        cond do
          updated.version != event.version ->
            audit!(updated, nil, actor, "event_updated", event.version, updated.version)

          map_size(changeset.changes) > 0 ->
            audit!(updated, nil, actor, "event_updated", nil, nil)

          true ->
            :ok
        end

        promote_waiting(updated)
        enqueue_pending_notifications(updated)
        updated
      else
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  # Answers to a removed question, or to one of another kind, are erased.
  # A removed question, another kind, and for health also another wording or
  # purpose: the consent was given for what the person read.
  defp dropped_questions(previous, event) do
    kept = MapSet.new(event.questions, &{&1.id, &1.kind, Answers.fingerprint(&1)})

    for q <- previous.questions,
        not MapSet.member?(kept, {q.id, q.kind, Answers.fingerprint(q)}),
        do: q.id
  end

  # Eventletter: people without a reply follow a changed reply mode
  defp sync_initial_states(previous, event) do
    old = initial_state(previous.reply_mode)
    new = initial_state(event.reply_mode)

    if old != new do
      event
      |> participants_query()
      |> where([p], p.state == ^old and is_nil(p.replied_at))
      |> Repo.update_all(set: [state: new, updated_at: now()])
    end

    if event.reply_mode == :opt_out and not is_nil(event.capacity) and
         (old != new or previous.capacity != event.capacity) and
         places_taken(event) > event.capacity do
      Repo.rollback(:capacity_exceeded)
    end
  end

  @doc """
  Duplicates an event as a new draft without participants.
  """
  @spec duplicate_event(Event.t(), map()) :: {:ok, Event.t()} | {:error, Ecto.Changeset.t()}
  def duplicate_event(%Event{} = event, overrides \\ %{}) do
    params =
      event
      |> Map.take([
        :type_id,
        :title,
        :description,
        :location,
        :external_url,
        :online_meeting_url,
        :meeting_point,
        :external_organiser,
        :invitation_text,
        :starts_at,
        :ends_at,
        :time_zone,
        :all_day,
        :reply_mode,
        :allow_maybe,
        :reply_deadline,
        :change_deadline,
        :capacity,
        :max_guests,
        :visibility,
        :waitlist_enabled,
        :language,
        :ask_guest_names,
        :sender_id
      ])
      |> Map.new(fn {k, v} -> {to_string(k), v} end)
      |> Map.merge(stringify(overrides))

    Repo.transaction(fn ->
      params
      |> Map.put("project_id", event.project_id)
      |> Event.creation_changeset()
      |> Ecto.Changeset.put_embed(:questions, event.questions)
      |> Repo.insert()
      |> case do
        {:ok, copy} ->
          Keila.Events.Reminders.copy_rules(event, copy)
          copy

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  @doc """
  Cancels an event. Participants who were invited and did not decline get a
  cancellation email when `notify: true` (default).
  """
  @spec cancel_event(Event.t(), actor(), keyword()) :: {:ok, Event.t()} | {:error, term()}
  def cancel_event(%Event{} = event, actor, opts \\ []) do
    now = now()

    Repo.transaction(
      fn ->
        event = lock_event!(event)

        if event.state in [:cancelled, :archived], do: Repo.rollback(:event_closed)

        event =
          event
          |> Ecto.Changeset.change(
            state: :cancelled,
            cancelled_at: now,
            version: event.version + 1
          )
          |> Repo.update!()

        audit!(event, nil, actor, "event_cancelled", nil, "cancelled")

        if Keyword.get(opts, :notify, true) do
          confirmed =
            from(n in Notification,
              where: n.event_id == ^event.id and n.kind == :confirmation,
              select: n.participant_id
            )

          invited? = not is_nil(event.invitations_sent_at)

          event
          |> participants_query()
          |> where([p], ^invited? or p.id in subquery(confirmed))
          |> where([p], p.state not in [:declined, :cancelled_by_organiser])
          |> where([p], not is_nil(p.contact_id))
          |> Repo.all()
          |> Enum.each(&insert_notification!(event, &1, :cancellation))
        end

        enqueue_pending_notifications(event)
        event
      end,
      timeout: :timer.minutes(5)
    )
  end

  @spec archive_event(Event.t(), actor()) :: {:ok, Event.t()} | {:error, Ecto.Changeset.t()}
  def archive_event(%Event{} = event, actor) do
    Repo.transaction(fn ->
      event = event |> lock_event!() |> Event.state_changeset(:archived) |> Repo.update!()
      audit!(event, nil, actor, "event_archived", nil, "archived")
      event
    end)
  end

  @spec delete_event(Event.t()) :: {:ok, Event.t()} | {:error, term()}
  def delete_event(%Event{state: :draft, invitations_sent_at: nil} = event) do
    Repo.transaction(fn ->
      event = lock_event!(event)

      if event.state != :draft or not is_nil(event.invitations_sent_at),
        do: Repo.rollback(:invitations_sent)

      if Repo.exists?(from(s in Keila.Events.Series, where: s.source_event_id == ^event.id)),
        do: Repo.rollback(:series_source)

      # The draft can be restored from the trash for 30 days (ADR 0015).
      :ok = Keila.Trash.put_event(event)

      case Repo.delete(event) do
        {:ok, event} ->
          # A deleted occurrence of a series is not created again (ADR 0006).
          Keila.Events.Recurring.remember_deleted(event)
          event

        {:error, changeset} ->
          Repo.rollback(changeset)
      end
    end)
  end

  def delete_event(%Event{}), do: {:error, :invitations_sent}

  # ---------------------------------------------------------------------------
  # Participants and invitations
  # ---------------------------------------------------------------------------

  @doc """
  Returns the contacts that would be invited for the given segments and
  contacts. Contacts that are unsubscribed or unreachable are excluded unless
  `include_inactive: true` is given. Contacts that are already participants
  are excluded.
  """
  @spec preview_invitees(Event.t(), [String.t()], [String.t()], keyword()) :: [Contact.t()]
  def preview_invitees(%Event{} = event, segment_ids, contact_ids, opts \\ []) do
    existing =
      from(p in Participant,
        where: p.event_id == ^event.id and not is_nil(p.contact_id),
        select: p.contact_id
      )
      |> Repo.all()

    select_contacts(event.project_id, segment_ids, contact_ids, existing, opts)
  end

  @doc """
  Returns the contacts of a project in the given segments and with the given
  ids, without the contacts in `exclude_ids`, sorted by name. Contacts that
  are unsubscribed or unreachable are excluded unless `include_inactive: true`
  is given. Shared with date polls.
  """
  @spec select_contacts(term(), [String.t()], [String.t()], [term()], keyword()) ::
          [Contact.t()]
  def select_contacts(project_id, segment_ids, contact_ids, exclude_ids, opts \\ []) do
    segment_filters =
      segment_ids
      |> Enum.map(&Keila.Contacts.get_project_segment(project_id, &1))
      |> Enum.reject(&is_nil/1)
      |> Enum.map(& &1.filter)

    by_segment =
      Enum.flat_map(segment_filters, fn filter ->
        Keila.Contacts.get_project_contacts(project_id, filter: filter, sort: false)
      end)

    by_id =
      if contact_ids == [] do
        []
      else
        from(c in Contact, where: c.project_id == ^project_id and c.id in ^contact_ids)
        |> Repo.all()
      end

    existing = MapSet.new(exclude_ids)
    include_inactive? = Keyword.get(opts, :include_inactive, false)

    # People who only registered for an event are not invited to others.
    (by_segment ++ by_id)
    |> Enum.reject(&Keila.Events.Registrations.registration_only?/1)
    |> Enum.uniq_by(& &1.id)
    |> Enum.reject(&MapSet.member?(existing, &1.id))
    |> Enum.filter(&(include_inactive? or &1.status == :active))
    |> Enum.sort_by(
      &{String.downcase(&1.last_name || ""), String.downcase(&1.first_name || ""), &1.email}
    )
  end

  @doc """
  Adds the given contacts as participants (snapshot). The initial reply state
  depends on the reply mode. Opt-out events with a capacity reject the
  invitation if the planned participants would exceed the capacity.

  Option `:source` describes where the contacts came from, for example the
  names of the segments; it is kept in the change history.
  """
  @spec add_participants(Event.t(), [String.t()], actor(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def add_participants(%Event{} = event, contact_ids, actor, opts \\ []) do
    cond do
      event.state in [:cancelled, :archived] ->
        {:error, :event_closed}

      event.reply_mode == :open ->
        {:error, :not_supported}

      true ->
        Repo.transaction(fn ->
          event = lock_event!(event)
          if event.state in [:cancelled, :archived], do: Repo.rollback(:event_closed)
          if event.reply_mode == :open, do: Repo.rollback(:not_supported)
          initial_state = initial_state(event.reply_mode)

          contact_ids =
            from(c in Contact,
              where: c.project_id == ^event.project_id and c.id in ^contact_ids,
              where: c.id in subquery(invitation_contact_ids(event)),
              select: c.id
            )
            |> Repo.all()

          now = now()

          rows =
            Enum.map(contact_ids, fn contact_id ->
              %{
                project_id: event.project_id,
                event_id: event.id,
                contact_id: contact_id,
                state: initial_state,
                guest_count: 0,
                link_version: 1,
                inserted_at: now,
                updated_at: now
              }
            end)

          {count, _} =
            insert_participants(rows,
              on_conflict: :nothing,
              conflict_target:
                {:unsafe_fragment, "(event_id, contact_id) WHERE contact_id IS NOT NULL"}
            )

          if event.reply_mode == :opt_out and not is_nil(event.capacity) and
               places_taken(event) > event.capacity do
            Repo.rollback(:capacity_exceeded)
          end

          # The source (for example the segment names) is kept for the send
          # check (ADR 0009).
          if count > 0,
            do: audit!(event, nil, actor, "participants_added", opts[:source], to_string(count))

          count
        end)
    end
  end

  @doc """
  Deletes the row for drafts only. Published registrations retain their event
  for the retention period and are marked `cancelled_by_organiser`.
  """
  @spec remove_participant(Participant.t(), actor()) :: {:ok, Participant.t()} | {:error, term()}
  def remove_participant(%Participant{} = participant, actor) do
    event = Repo.get!(Event, participant.event_id)

    Repo.transaction(fn ->
      event = lock_event!(event)

      # Read again under the lock: a reply may have arrived in between.
      participant = Repo.get(Participant, participant.id) || Repo.rollback(:not_found)

      result =
        if event.state == :draft and is_nil(event.invitations_sent_at),
          do: Repo.delete(participant),
          else: set_state(participant, event, :cancelled_by_organiser, actor)

      case result do
        {:ok, removed} ->
          promote_waiting(event)
          enqueue_pending_notifications(event)
          removed

        {:error, reason} ->
          Repo.rollback(reason)
      end
    end)
  end

  defp insert_participants(rows, opts) do
    rows
    |> Enum.chunk_every(1_000)
    |> Enum.reduce({0, nil}, fn batch, {total, _} ->
      {n, _} = Repo.insert_all(Participant, batch, opts)
      {total + n, nil}
    end)
  end

  defp initial_state(:opt_out), do: :planned
  defp initial_state(_mode), do: :pending

  @spec get_event_participants(Event.t()) :: [Participant.t()]
  def get_event_participants(%Event{} = event) do
    event
    |> participants_query()
    |> join(:left, [p], c in assoc(p, :contact))
    |> order_by([p, c], asc: c.last_name, asc: c.first_name, asc: c.email)
    |> preload([p, c], contact: c)
    |> Repo.all()
  end

  @spec get_participant(Participant.id()) :: Participant.t() | nil
  def get_participant(id), do: Repo.get(Participant, id)

  @spec get_event_participant(Event.t(), Participant.id()) :: Participant.t() | nil
  def get_event_participant(%Event{id: event_id}, id) do
    Repo.get_by(Participant, event_id: event_id, id: id)
  end

  @doc false
  def invitation_contact_ids(event) do
    from(c in Contact, where: c.project_id == ^event.project_id, select: c.id)
    |> Keila.Contacts.Query.apply(
      filter: Keila.Events.Registrations.audience_filter(nil),
      sort: false
    )
  end

  defp participants_query(%Event{id: event_id}) do
    from(p in Participant, where: p.event_id == ^event_id)
  end

  @doc """
  Returns counts per reply state and the number of expected participants
  (according to the reply mode), guests included (`:guests` alone).
  Rows whose contact was deleted are counted separately as `:removed`.
  """
  @spec counts(Event.t()) :: %{atom() => non_neg_integer()}
  def counts(%Event{id: id} = event), do: counts_by_event([event])[id]

  @doc "The counts of `counts/1` for several events, read at once."
  @spec counts_by_event([Event.t()]) :: %{Event.id() => %{atom() => non_neg_integer()}}
  def counts_by_event(events) do
    ids = Enum.map(events, & &1.id)

    rows =
      from(p in Participant,
        where: p.event_id in ^ids,
        group_by: [p.event_id, p.state, is_nil(p.contact_id)],
        select:
          {p.event_id, p.state, is_nil(p.contact_id), count(p.id),
           coalesce(sum(p.guest_count), 0)}
      )
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0))

    Map.new(events, &{&1.id, summarize(&1, Map.get(rows, &1.id, []))})
  end

  defp summarize(event, rows) do
    {removed, present} = Enum.split_with(rows, &elem(&1, 2))
    by_state = Map.new(present, fn {_, state, _, count, _} -> {state, count} end)
    counts = Map.merge(Map.new(Participant.states(), &{&1, 0}), by_state)
    expected_states = expected_states(event.reply_mode)

    guests =
      for {_, state, _, _, guests} <- present, state in expected_states, reduce: 0 do
        sum -> sum + guests
      end

    expected = expected_states |> Enum.map(&counts[&1]) |> Enum.sum()

    counts
    |> Map.put(:expected, expected + guests)
    |> Map.put(:guests, guests)
    |> Map.put(:removed, removed |> Enum.map(&elem(&1, 3)) |> Enum.sum())
    |> Map.put(:total, by_state |> Map.values() |> Enum.sum())
  end

  @doc "States that count as expected attendance for a reply mode."
  @spec expected_states(atom()) :: [atom()]
  def expected_states(mode), do: Map.fetch!(@expected_states, mode)

  # ---------------------------------------------------------------------------
  # Replies
  # ---------------------------------------------------------------------------

  @doc """
  Changes the reply of a participant. `action` is `:accept`, `:decline` or
  `:maybe`. The option `:guests` says how many guests come along; without it
  the number stays.

  Checks reply mode, event state, deadlines and places in one transaction.
  The event row is locked before reading the reply. Organisers (`{:user, id}`)
  are not bound by deadlines.

  With a waiting list, a reply that finds no place puts the person on it
  (state `:waitlisted`), and places that become free go to the people waiting.

  Returns `{:error, reason}` with reason one of `:event_closed`,
  `:no_reply_possible`, `:invalid_action`, `:deadline_passed`,
  `:change_deadline_passed`, `:full`, `:removed`.
  """
  @spec reply(Participant.t() | Participant.id(), atom(), keyword()) ::
          {:ok, Participant.t()} | {:error, atom()}
  def reply(participant, action, opts \\ [])

  def reply(%Participant{} = participant, action, opts) do
    actor = Keyword.get(opts, :actor, :participant)

    Repo.transaction(fn ->
      event = lock_event!(%Event{id: participant.event_id})
      participant = Repo.get!(Participant, participant.id)

      with :ok <- check_event_open(event),
           :ok <- check_participant(participant),
           {:ok, wanted_state} <- state_for_action(event, participant, action),
           :ok <- check_deadlines(event, participant, actor),
           guests = guests_for(event, participant, action, opts),
           {:ok, new_state} <- check_capacity(event, participant, wanted_state, guests) do
        result =
          if new_state == participant.state and guests == participant.guest_count do
            participant
          else
            updated = do_set_state(participant, event, new_state, actor, guests)

            # Eventletter: only the notifications of this change are enqueued
            event |> promote_waiting() |> enqueue_notifications()
            Repo.get!(Participant, updated.id)
          end

        store_answers(result, event, opts)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  def reply(participant_id, action, opts) do
    case get_participant(participant_id) do
      nil -> {:error, :not_found}
      participant -> reply(participant, action, opts)
    end
  end

  # Only a reply that brings answers changes them; a reply of an organiser
  # leaves them as they are. Signing out erases them in `do_set_state/5`.
  defp store_answers(%{state: state} = participant, event, opts)
       when state in [:accepted, :maybe, :waitlisted] do
    changes =
      case Keyword.fetch(opts, :answers) do
        {:ok, {:stored, answers, names}} ->
          [
            answers: Answers.revalidate(event, answers),
            guest_names: Answers.clean_names(event, names, participant.guest_count)
          ]

        {:ok, %{} = form} ->
          [
            answers:
              Answers.clean(
                event,
                form["answers"],
                form["consents"],
                form["seen"],
                participant.answers
              ),
            guest_names: Answers.clean_names(event, form["guest_names"], participant.guest_count)
          ]

        :error ->
          []
      end

    if changes == [],
      do: participant,
      else: participant |> Ecto.Changeset.change(changes) |> Repo.update!()
  end

  defp store_answers(participant, _event, _opts), do: participant

  # Guests only come with someone who attends, at most as many as the event
  # allows.
  defp guests_for(event, participant, :accept, opts) do
    opts
    |> Keyword.get(:guests, participant.guest_count)
    |> max(0)
    |> min(event.max_guests)
  end

  defp guests_for(_event, _participant, _action, _opts), do: 0

  @doc """
  Signs a participant out, also after deadlines and for a closed event, and
  lets the waiting list move up.
  """
  @spec sign_out(Participant.t()) :: :ok
  def sign_out(%Participant{id: id, event_id: event_id}) do
    {:ok, _} =
      Repo.transaction(fn ->
        event = lock_event!(%Event{id: event_id})
        participant = Repo.get!(Participant, id)

        if participant.state not in [:declined, :cancelled_by_organiser] do
          do_set_state(participant, event, :declined, :participant, 0)
          event |> promote_waiting() |> enqueue_notifications()
        end
      end)

    :ok
  end

  @doc """
  Returns why the participant cannot reply on the public page right now, or
  `nil`. Uses the same rules as `reply/3` for a participant, so the page
  offers the buttons only when a reply would be accepted. The server still
  checks again when the reply arrives.
  """
  @spec reply_blocker(Event.t(), Participant.t(), DateTime.t()) :: atom() | nil
  def reply_blocker(%Event{} = event, %Participant{} = participant, now \\ DateTime.utc_now()) do
    with :ok <- check_event_open(event),
         :ok <- check_participant(participant),
         :ok <- if(event.reply_mode == :info, do: {:error, :no_reply_possible}, else: :ok),
         :ok <- check_deadlines(event, participant, :participant, now) do
      nil
    else
      {:error, reason} -> reason
    end
  end

  defp check_event_open(%Event{state: :published}), do: :ok
  defp check_event_open(%Event{}), do: {:error, :event_closed}

  defp check_participant(%Participant{contact_id: nil}), do: {:error, :removed}
  defp check_participant(%Participant{state: :cancelled_by_organiser}), do: {:error, :removed}
  defp check_participant(%Participant{}), do: :ok

  defp state_for_action(%Event{reply_mode: :info}, _participant, _action),
    do: {:error, :no_reply_possible}

  defp state_for_action(%Event{}, _participant, :accept), do: {:ok, :accepted}
  defp state_for_action(%Event{}, _participant, :decline), do: {:ok, :declined}

  defp state_for_action(%Event{reply_mode: :explicit, allow_maybe: true}, _participant, :maybe),
    do: {:ok, :maybe}

  defp state_for_action(_event, _participant, _action), do: {:error, :invalid_action}

  defp check_deadlines(event, participant, actor, now \\ DateTime.utc_now())

  defp check_deadlines(_event, _participant, {:user, _}, _now), do: :ok

  defp check_deadlines(event, participant, _actor, now) do
    first_reply? = is_nil(participant.replied_at)

    cond do
      first_reply? and passed?(event.reply_deadline, now) ->
        {:error, :deadline_passed}

      not first_reply? and passed?(event.change_deadline || event.reply_deadline, now) ->
        {:error, :change_deadline_passed}

      passed?(event.starts_at, now) ->
        {:error, :deadline_passed}

      true ->
        :ok
    end
  end

  defp passed?(nil, _now), do: false
  defp passed?(deadline, now), do: DateTime.compare(now, deadline) == :gt

  defp check_capacity(%Event{capacity: nil}, _participant, new_state, _guests),
    do: {:ok, new_state}

  defp check_capacity(%Event{} = event, participant, new_state, guests) do
    expected = expected_states(event.reply_mode)
    attends? = participant.state in expected

    cond do
      new_state not in expected -> {:ok, new_state}
      attends? and guests <= participant.guest_count -> {:ok, new_state}
      places_taken(event, participant.id) + 1 + guests <= event.capacity -> {:ok, new_state}
      # Whoever has a place keeps it; only the additional guests do not fit.
      attends? -> {:error, :full}
      event.waitlist_enabled -> {:ok, :waitlisted}
      true -> {:error, :full}
    end
  end

  @doc """
  Places taken by the people who are expected and their guests, without
  `except_id`.
  """
  @spec places_taken(Event.t(), Participant.id() | nil) :: non_neg_integer()
  def places_taken(%Event{} = event, except_id \\ nil) do
    query =
      event
      |> participants_query()
      |> where([p], p.state in ^expected_states(event.reply_mode) and not is_nil(p.contact_id))

    query = if except_id, do: where(query, [p], p.id != ^except_id), else: query

    query
    |> select([p], coalesce(sum(1 + p.guest_count), 0))
    |> Repo.one()
  end

  @doc """
  Whether a change to the event can give a place to someone on the waiting
  list, who then gets an email.
  """
  @spec someone_may_move_up?(Event.t()) :: boolean()
  def someone_may_move_up?(%Event{state: :published} = event) do
    Participant
    |> where([p], p.event_id == ^event.id)
    |> where([p], p.state == :waitlisted and not is_nil(p.contact_id))
    |> Repo.exists?()
  end

  def someone_may_move_up?(%Event{}), do: false

  # Gives free places to the waiting list, in the order in which people joined
  # it. Who does not fit with their guests waits on; a smaller group behind
  # them can move up. The caller holds the lock on the event.
  defp promote_waiting(%Event{waitlist_enabled: true, state: :published} = event) do
    if passed?(event.starts_at, DateTime.utc_now()) do
      []
    else
      free = if event.capacity, do: event.capacity - places_taken(event)

      event
      |> participants_query()
      |> where([p], p.state == :waitlisted and not is_nil(p.contact_id))
      |> order_by([p], asc: p.waitlisted_at, asc: p.id)
      |> Repo.all()
      |> Enum.flat_map_reduce(free, &promote(event, &1, &2))
      |> elem(0)
    end
  end

  defp promote_waiting(%Event{}), do: []

  defp promote(event, participant, free) do
    needed = 1 + participant.guest_count

    if is_nil(free) or needed <= free do
      do_set_state(participant, event, :accepted, :system, participant.guest_count)
      {:ok, notification} = insert_promotion!(event, participant)
      {List.wrap(notification.id), free && free - needed}
    else
      {[], free}
    end
  end

  # One email each time somebody moves up.
  defp insert_promotion!(event, participant) do
    since = participant.waitlisted_at || participant.updated_at

    {:ok, _} =
      %{
        project_id: event.project_id,
        event_id: event.id,
        participant_id: participant.id,
        kind: :promoted,
        event_version: event.version,
        dedupe_key: "promoted:#{participant.id}:#{inspect(since)}"
      }
      |> Notification.creation_changeset()
      |> Repo.insert(on_conflict: :nothing, conflict_target: :dedupe_key)
  end

  defp set_state(participant, event, state, actor) do
    Repo.transaction(fn ->
      do_set_state(participant, event, state, actor, participant.guest_count)
    end)
  end

  defp do_set_state(participant, event, state, actor, guests) do
    replied_by =
      case actor do
        {:user, _} -> :organiser
        :system -> :system
        _ -> :self
      end

    waitlisted_at =
      cond do
        state != :waitlisted -> nil
        participant.state == :waitlisted -> participant.waitlisted_at
        true -> DateTime.utc_now()
      end

    updated =
      participant
      |> Participant.reply_changeset(state, replied_by)
      |> Ecto.Changeset.change(guest_count: guests, waitlisted_at: waitlisted_at)
      |> drop_answers(state, guests)
      |> Repo.update!()

    audit!(
      event,
      participant,
      actor,
      "reply_changed",
      to_string(participant.state),
      to_string(state)
    )

    updated
  end

  defp drop_answers(changeset, state, _guests)
       when state in [:declined, :cancelled_by_organiser],
       do: Ecto.Changeset.change(changeset, answers: nil, guest_names: nil)

  defp drop_answers(changeset, _state, guests) do
    case changeset.data.guest_names do
      names when is_list(names) and length(names) > guests ->
        names = Enum.take(names, guests)
        Ecto.Changeset.change(changeset, guest_names: if(names != [], do: names))

      _ ->
        changeset
    end
  end

  # ---------------------------------------------------------------------------
  # Personal reply links
  # ---------------------------------------------------------------------------

  @doc """
  Returns the HMAC for a participant's reply link. It covers the participant
  id and the link version (see `Keila.PersonalLinks`).
  """
  @spec reply_link_hmac(Participant.id(), integer()) :: String.t()
  def reply_link_hmac(participant_id, link_version),
    do: Keila.PersonalLinks.hmac("event-reply", participant_id, link_version)

  @doc """
  Checks a reply link. Returns the participant if the HMAC is valid for the
  participant's current link version. The comparison runs in constant time.
  """
  @spec verify_reply_link(String.t(), String.t(), String.t()) ::
          {:ok, Participant.t()} | :error
  def verify_reply_link(participant_id, link_version, hmac),
    do:
      Keila.PersonalLinks.verify(
        "event-reply",
        participant_id,
        link_version,
        hmac,
        &get_participant/1
      )

  @doc "Returns the personal reply URL of a participant."
  @spec reply_url(Participant.t()) :: String.t()
  def reply_url(%Participant{} = participant) do
    hmac = reply_link_hmac(participant.id, participant.link_version)

    KeilaWeb.Router.Helpers.public_event_url(
      KeilaWeb.Endpoint,
      :link,
      participant.id,
      participant.link_version,
      hmac
    )
  end

  @doc "Returns the personal link that withdraws the consent of a participant (ADR 0032)."
  @spec withdraw_url(Participant.t()) :: String.t()
  def withdraw_url(%Participant{} = participant) do
    hmac = Keila.PersonalLinks.hmac("event-withdraw", participant.id, participant.link_version)

    KeilaWeb.Router.Helpers.public_event_url(
      KeilaWeb.Endpoint,
      :withdraw,
      participant.id,
      participant.link_version,
      hmac
    )
  end

  @doc "Checks a withdraw link like `verify_reply_link/3`; the link is made for this purpose only."
  @spec verify_withdraw_link(String.t(), String.t(), String.t()) ::
          {:ok, Participant.t()} | :error
  def verify_withdraw_link(participant_id, link_version, hmac),
    do:
      Keila.PersonalLinks.verify(
        "event-withdraw",
        participant_id,
        link_version,
        hmac,
        &get_participant/1
      )

  @doc "Revokes all reply links of a participant issued so far."
  @spec revoke_reply_link(Participant.t(), actor()) :: {:ok, Participant.t()}
  def revoke_reply_link(%Participant{} = participant, actor) do
    Repo.transaction(fn ->
      updated =
        participant
        |> Ecto.Changeset.change(link_version: participant.link_version + 1)
        |> Repo.update!()

      event = Repo.get!(Event, participant.event_id)
      audit!(event, participant, actor, "link_revoked", nil, nil)
      updated
    end)
  end

  @doc """
  Marks that emails do not reach a participant (`failed?: true`), or takes
  the mark back. The change is recorded in the event history.
  """
  @spec set_delivery_failed(Participant.t(), boolean(), actor()) ::
          {:ok, Participant.t()} | {:error, term()}
  def set_delivery_failed(%Participant{} = participant, failed?, actor) do
    Repo.transaction(fn ->
      updated =
        participant
        |> Ecto.Changeset.change(
          delivery_failed_at: if(failed?, do: now()),
          delivery_failed_by: if(failed?, do: actor_id(actor))
        )
        |> Repo.update!()

      event = Repo.get!(Event, participant.event_id)
      action = if failed?, do: "delivery_failed_marked", else: "delivery_failed_cleared"
      audit!(event, participant, actor, action, nil, nil)
      updated
    end)
  end

  defp actor_id({:user, id}), do: to_string(id)
  defp actor_id(_actor), do: nil

  @doc "Delivery status per participant id, see `Keila.Delivery`."
  @spec delivery_statuses(Event.t(), [Participant.t()]) :: %{
          Participant.id() => Keila.Delivery.status()
        }
  def delivery_statuses(%Event{id: event_id}, participants),
    do: Keila.Delivery.statuses(Notification, :event_id, event_id, participants)

  # ---------------------------------------------------------------------------
  # Sending
  # ---------------------------------------------------------------------------

  @doc """
  Sends invitations to all participants who have not received one yet and
  publishes the event. Requires a sender.
  """
  @spec send_invitations(Event.t(), actor()) :: {:ok, non_neg_integer()} | {:error, term()}
  def send_invitations(%Event{} = event, actor) do
    cond do
      event.state in [:cancelled, :archived] ->
        {:error, :event_closed}

      is_nil(event.sender_id) ->
        {:error, :no_sender}

      true ->
        Repo.transaction(
          fn ->
            event = lock_event!(event)

            if event.state in [:cancelled, :archived], do: Repo.rollback(:event_closed)
            if is_nil(event.sender_id), do: Repo.rollback(:no_sender)

            invited =
              from(n in Notification,
                where: n.event_id == ^event.id and n.kind in [:invitation, :confirmation],
                select: n.participant_id
              )

            participants =
              event
              |> participants_query()
              |> where([p], not is_nil(p.contact_id) and p.state != :cancelled_by_organiser)
              |> where([p], p.id not in subquery(invited))
              |> where([p], p.contact_id in subquery(invitation_contact_ids(event)))
              |> Repo.all()

            Enum.each(participants, &insert_notification!(event, &1, :invitation))

            event
            |> Ecto.Changeset.change(
              state: :published,
              invitations_sent_at: event.invitations_sent_at || now()
            )
            |> Repo.update!()

            audit!(event, nil, actor, "invitations_sent", nil, to_string(length(participants)))
            enqueue_pending_notifications(event)
            length(participants)
          end,
          timeout: :timer.minutes(5)
        )
    end
  end

  @doc """
  Publishes a draft with a public registration page, without sending
  invitations (ADR 0031). Needs a sender for the confirmation emails.
  """
  @spec open_registration(Event.t(), actor()) :: {:ok, Event.t()} | {:error, atom()}
  def open_registration(%Event{} = event, actor) do
    Repo.transaction(fn ->
      event = lock_event!(event)

      cond do
        event.state != :draft ->
          Repo.rollback(:event_closed)

        event.visibility != :public or event.reply_mode == :info ->
          Repo.rollback(:not_supported)

        is_nil(event.sender_id) ->
          Repo.rollback(:no_sender)

        # Who is responsible for the data must be named first (ADR 0032).
        not Keila.Privacy.ready?(event.project_id) ->
          Repo.rollback(:privacy_not_ready)

        true ->
          updated = event |> Event.state_changeset(:published) |> Repo.update!()
          audit!(updated, nil, actor, "registration_opened", nil, "published")
          updated
      end
    end)
  end

  @doc "Sends the email that confirms a registration, with the personal link."
  @spec send_confirmation(Event.t(), Participant.t()) :: :ok
  def send_confirmation(%Event{} = event, %Participant{} = participant) do
    {:ok, :ok} =
      Repo.transaction(fn ->
        :ok = record_confirmation(event, participant)
        enqueue_pending_notifications(event)
      end)

    :ok
  end

  @doc "Records the confirmation while the registration still holds the event lock."
  @spec record_confirmation(Event.t(), Participant.t()) :: :ok
  def record_confirmation(%Event{} = event, %Participant{} = participant) do
    insert_notification!(event, participant, :confirmation)
    :ok
  end

  @doc """
  Sends an update email for the current event version to all participants
  who have not declined.
  """
  @spec send_updates(Event.t(), actor()) :: {:ok, non_neg_integer()} | {:error, term()}
  def send_updates(%Event{} = event, actor) do
    Repo.transaction(
      fn ->
        event = lock_event!(event)

        if event.state != :published, do: Repo.rollback(:event_closed)

        participants =
          event
          |> participants_query()
          |> where([p], not is_nil(p.contact_id))
          |> where([p], p.state not in [:declined, :cancelled_by_organiser])
          |> Repo.all()

        count =
          Enum.count(participants, fn participant ->
            match?(
              {:ok, %Notification{id: id}} when not is_nil(id),
              insert_notification(event, participant, :update)
            )
          end)

        audit!(event, nil, actor, "updates_sent", nil, to_string(count))
        enqueue_pending_notifications(event)
        count
      end,
      timeout: :timer.minutes(5)
    )
  end

  @doc """
  Sends the reminder now to everyone without a reply (ADR 0009, step 2) and
  records it in the change history. See `Keila.Events.Reminders.remind_now/2`.
  """
  @spec remind_now(Event.t(), actor(), DateTime.t()) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def remind_now(%Event{} = event, actor, now \\ DateTime.utc_now()) do
    with {:ok, count} <- Keila.Events.Reminders.remind_now(event, now) do
      audit!(event, nil, actor, "reminders_sent", nil, to_string(count))
      {:ok, count}
    end
  end

  defp insert_notification(event, participant, kind) do
    %{
      project_id: event.project_id,
      event_id: event.id,
      participant_id: participant.id,
      kind: kind,
      event_version: event.version
    }
    |> Notification.creation_changeset()
    |> Repo.insert(on_conflict: :nothing, conflict_target: :dedupe_key)
  end

  defp insert_notification!(event, participant, kind) do
    {:ok, notification} = insert_notification(event, participant, kind)
    notification
  end

  @doc false
  def enqueue_pending_notifications(%Event{id: event_id}) do
    from(n in Notification, where: n.event_id == ^event_id and n.state == :pending, select: n.id)
    |> Repo.all()
    |> enqueue_notifications()
  end

  defp enqueue_notifications(ids) do
    ids
    |> Enum.chunk_every(500)
    |> Enum.each(fn batch ->
      batch
      |> Enum.map(&Keila.Events.NotificationWorker.new(%{"notification_id" => &1}))
      |> Oban.insert_all()
    end)

    :ok
  end

  # ---------------------------------------------------------------------------
  # Attendance (ADR 0006)
  # ---------------------------------------------------------------------------

  @doc """
  Participants for the attendance list: everyone with a contact who was not
  removed by the organiser, people expected to come first, then by name.
  """
  @spec attendance_list(Event.t()) :: [Participant.t()]
  def attendance_list(%Event{} = event) do
    expected = MapSet.new(expected_states(event.reply_mode))

    event
    |> get_event_participants()
    |> Enum.reject(&(is_nil(&1.contact) or &1.state == :cancelled_by_organiser))
    |> Enum.sort_by(fn p ->
      {if(MapSet.member?(expected, p.state), do: 0, else: 1),
       String.downcase(p.contact.last_name || ""), String.downcase(p.contact.first_name || ""),
       p.contact.email}
    end)
  end

  @doc """
  Records the attendance of a participant (`:present`, `:absent`,
  `:excused`, or `nil` to clear it). Separate from the reply; every change is
  written to the audit log. Only organisers can do this.
  """
  @spec set_attendance(Participant.t(), atom() | nil, {:user, term()}) ::
          {:ok, Participant.t()} | {:error, atom()}
  def set_attendance(%Participant{} = participant, attendance, {:user, _} = actor) do
    cond do
      attendance not in [nil | Participant.attendance_values()] ->
        {:error, :invalid_attendance}

      is_nil(participant.contact_id) or participant.state == :cancelled_by_organiser ->
        {:error, :removed}

      participant.attendance == attendance ->
        {:ok, participant}

      true ->
        event = Repo.get!(Event, participant.event_id)

        Repo.transaction(fn ->
          updated =
            participant |> Participant.attendance_changeset(attendance) |> Repo.update!()

          audit!(event, participant, actor, "attendance", participant.attendance, attendance)
          updated
        end)
    end
  end

  @doc """
  Counts of attendance values of an event, over the same participants as
  `attendance_list/1`.
  """
  @spec attendance_counts(Event.t()) :: %{atom() => non_neg_integer()}
  def attendance_counts(%Event{} = event) do
    counts =
      event
      |> participants_query()
      |> where([p], not is_nil(p.contact_id) and p.state != :cancelled_by_organiser)
      |> where([p], not is_nil(p.attendance))
      |> group_by([p], p.attendance)
      |> select([p], {p.attendance, count(p.id)})
      |> Repo.all()
      |> Map.new()

    Map.new(Participant.attendance_values(), &{&1, Map.get(counts, &1, 0)})
  end

  # ---------------------------------------------------------------------------
  # Export and audit
  # ---------------------------------------------------------------------------

  @doc """
  Returns the participant list as CSV (header row plus one row per
  participant). Callers must check that the user is a project admin.
  """
  @spec participants_csv(Event.t()) :: String.t()
  def participants_csv(%Event{} = event), do: event |> participants_table() |> to_csv()

  @doc "The participant list as rows, the header first."
  @spec participants_table(Event.t()) :: [[term()]]
  def participants_table(%Event{} = event) do
    header = [
      "email",
      "first_name",
      "last_name",
      "reply",
      "replied_at",
      "replied_by",
      "attendance"
    ]

    guests = if event.max_guests > 0, do: ["guests"], else: []
    names = if Answers.guest_names?(event), do: ["guest_names"], else: []
    header = header ++ guests ++ names ++ Enum.map(event.questions, & &1.label)

    rows =
      event
      |> get_event_participants()
      |> Enum.reject(&is_nil(&1.contact))
      |> Enum.map(fn p ->
        [
          p.contact.email,
          p.contact.first_name,
          p.contact.last_name,
          export_state(event, p.state),
          p.replied_at && DateTime.to_iso8601(p.replied_at),
          p.replied_by && to_string(p.replied_by),
          p.attendance && to_string(p.attendance)
        ] ++
          if(guests == [], do: [], else: [p.guest_count]) ++
          if(names == [], do: [], else: [p.guest_names && Enum.join(p.guest_names, "; ")]) ++
          Enum.map(event.questions, &Answers.value(p.answers, &1))
      end)

    [header | rows]
  end

  @doc """
  Encodes rows as CSV with CRLF line ends. Values that start like a formula
  are prefixed with `'` (also used by the export of date polls).
  """
  @spec to_csv([[term()]]) :: String.t()
  def to_csv(rows) do
    rows
    |> Enum.map_join("\r\n", fn row -> Enum.map_join(row, ",", &csv_field/1) end)
    |> Kernel.<>("\r\n")
  end

  # "planned" is never exported as "accepted".
  defp export_state(_event, state), do: to_string(state)

  defp csv_field(nil), do: ""

  defp csv_field(value) do
    # Prevent formula injection in spreadsheet applications.
    value = value |> to_string() |> Keila.Tables.safe_text()

    if String.contains?(value, [",", "\"", "\n", "\r"]),
      do: "\"" <> String.replace(value, "\"", "\"\"") <> "\"",
      else: value
  end

  # ---------------------------------------------------------------------------
  # Attachments
  # ---------------------------------------------------------------------------

  @max_attachments Attachment.max_files()

  @doc "Lists the attachments of an event without their content."
  @spec get_event_attachments(Event.t()) :: [Attachment.t()]
  def get_event_attachments(%Event{id: event_id}) do
    from(a in Attachment,
      where: a.event_id == ^event_id,
      order_by: [asc: a.inserted_at, asc: a.id]
    )
    |> Repo.all()
  end

  @doc "Returns one attachment of an event including its content, or `nil`."
  @spec get_event_attachment(Event.t(), term()) :: Attachment.t() | nil
  def get_event_attachment(%Event{id: event_id}, id) do
    from(a in Attachment,
      where: a.event_id == ^event_id and a.id == ^id,
      select: a,
      select_merge: %{data: a.data}
    )
    |> Repo.one()
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc """
  Adds a PDF file to an event. It is sent with invitations, updates and
  reminders. An event can have up to #{@max_attachments} files with at most
  10 MB together.

  `upload` needs `:path` (a readable file) and `:filename`.
  """
  @spec add_attachment(Event.t(), %{path: Path.t(), filename: String.t()}, actor()) ::
          {:ok, Attachment.t()}
          | {:error,
             :event_closed | :not_a_pdf | :too_large | :too_many_files | Ecto.Changeset.t()}
  def add_attachment(%Event{} = event, %{path: path, filename: filename}, actor) do
    with :ok <- check_editable(event),
         {:ok, data} <- File.read(path),
         :ok <- check_pdf(data) do
      Repo.transaction(fn ->
        event = lock_editable_event!(event)
        existing = get_event_attachments(event)
        size = byte_size(data)

        cond do
          length(existing) >= @max_attachments ->
            Repo.rollback(:too_many_files)

          Enum.sum_by(existing, & &1.byte_size) + size > Attachment.max_byte_size() ->
            Repo.rollback(:too_large)

          true ->
            %{
              project_id: event.project_id,
              event_id: event.id,
              filename: Attachment.clean_filename(filename),
              content_type: "application/pdf",
              byte_size: size,
              data: data
            }
            |> Attachment.creation_changeset()
            |> Repo.insert()
            |> case do
              {:ok, attachment} ->
                audit!(event, nil, actor, "attachment_added", nil, attachment.filename)
                %{attachment | data: nil}

              {:error, changeset} ->
                Repo.rollback(changeset)
            end
        end
      end)
    end
  end

  @doc "Removes an attachment from an event."
  @spec delete_attachment(Event.t(), Attachment.t(), actor()) ::
          {:ok, Attachment.t()} | {:error, term()}
  def delete_attachment(%Event{} = event, %Attachment{event_id: event_id} = attachment, actor)
      when event_id == event.id do
    with :ok <- check_editable(event) do
      Repo.transaction(fn ->
        event = lock_editable_event!(event)
        deleted = Repo.delete!(attachment)
        audit!(event, nil, actor, "attachment_removed", attachment.filename, nil)
        deleted
      end)
    end
  end

  @doc """
  Records the current files of an event as attachments of a message
  (table `message_attachments`, ADR 0003). Called when an invitation,
  update or reminder message is created.
  """
  @spec attach_event_files(Keila.Mailings.Message.t(), Event.t()) :: :ok
  def attach_event_files(%Keila.Mailings.Message{id: message_id}, %Event{} = event) do
    event
    |> get_event_attachments()
    |> Enum.with_index()
    |> Enum.each(fn {attachment, position} ->
      %{
        message_id: message_id,
        file_id: attachment.id,
        filename: attachment.filename,
        content_type: attachment.content_type,
        position: position
      }
      |> MessageAttachment.creation_changeset()
      |> Repo.insert!()
    end)
  end

  @doc """
  Returns the files attached to a message, as `Swoosh.Attachment` structs.

  Returns `{:error, :attachment_missing}` when a file was deleted after the
  message was created, so that no incomplete message is sent. Called by
  `Keila.Mailings.DeliveryWorker` for every message.
  """
  @spec message_attachments(term()) ::
          {:ok, [Swoosh.Attachment.t()]} | {:error, :attachment_missing}
  def message_attachments(message_id) do
    rows =
      from(ma in MessageAttachment,
        left_join: f in Attachment,
        on: f.id == ma.file_id,
        where: ma.message_id == ^message_id,
        order_by: [asc: ma.position, asc: ma.id],
        select: {ma.filename, ma.content_type, coalesce(ma.data, f.data)}
      )
      |> Repo.all()

    if Enum.any?(rows, fn {_filename, _content_type, data} -> is_nil(data) end) do
      {:error, :attachment_missing}
    else
      {:ok,
       Enum.map(rows, fn {filename, content_type, data} ->
         Swoosh.Attachment.new({:data, data}, filename: filename, content_type: content_type)
       end)}
    end
  end

  defp lock_editable_event!(event) do
    event = lock_event!(event)

    case check_editable(event) do
      :ok -> event
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp check_editable(%Event{state: state}) when state in [:draft, :published], do: :ok
  defp check_editable(%Event{}), do: {:error, :event_closed}

  defp check_pdf(data), do: if(Attachment.pdf?(data), do: :ok, else: {:error, :not_a_pdf})

  @spec get_audit_entries(Event.t(), pos_integer() | nil) :: [AuditEntry.t()]
  def get_audit_entries(%Event{id: event_id}, limit \\ nil) do
    query =
      from(a in AuditEntry,
        where: a.event_id == ^event_id,
        order_by: [desc: a.inserted_at, desc: a.id]
      )

    query = if limit, do: from(a in query, limit: ^limit), else: query
    Repo.all(query)
  end

  @doc false
  # Change history entry for event features in their own modules.
  def audit(event, participant, actor, action, old_state, new_state),
    do: audit!(event, participant, actor, action, old_state, new_state)

  defp audit!(event, participant, actor, action, old_state, new_state) do
    {actor_type, actor_id} =
      case actor do
        {:user, id} -> {:user, to_string(id)}
        :system -> {:system, nil}
        _ -> {:participant, participant && to_string(participant.id)}
      end

    %{
      project_id: event.project_id,
      event_id: event.id,
      participant_id: participant && participant.id,
      actor_type: actor_type,
      actor_id: actor_id,
      action: action,
      old_state: old_state && to_string(old_state),
      new_state: new_state && to_string(new_state)
    }
    |> AuditEntry.changeset()
    |> Repo.insert!()
  end

  # Not `FOR UPDATE`: a transaction that added a participant holds a share lock
  # on the key of the event, and two of those would deadlock. The lock still
  # conflicts with itself and with deleting the event, so callers run one after
  # the other. Only an insert that refers to the event is not held back.
  defp lock_event!(%Event{id: id}) do
    from(e in Event, where: e.id == ^id, lock: "FOR NO KEY UPDATE") |> Repo.one!()
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)

  defp stringify(params) when is_map(params) do
    Map.new(params, fn {k, v} -> {to_string(k), v} end)
  end
end
