defmodule Keila.Events.Recurring do
  @moduledoc """
  Recurring events (ADR 0006).

  A series is created from an existing event, which becomes its first
  occurrence and its source: new occurrences copy the source's content,
  local start time, duration, time zone, deadlines and invitees. Occurrences
  are created as drafts up to the series' horizon, by `generate/2` when the
  series is created or changed and by a daily job
  (`Keila.Events.SeriesWorker`). Nothing is sent without a click.

  Times are computed from the local start time in the event's time zone for
  each date, so occurrences keep their local time across daylight saving
  time changes.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Events
  alias Keila.Events.{Event, Notification, Participant, Recurrence, Reminders, Series}

  # Content copied from the source event into new occurrences.
  @content_fields [
    :type_id,
    :title,
    :description,
    :location,
    :external_url,
    :online_meeting_url,
    :meeting_point,
    :external_organiser,
    :invitation_text,
    :access_code,
    :access_code_in_emails,
    :signatur,
    :template_id,
    :time_zone,
    :all_day,
    :reply_mode,
    :allow_maybe,
    :capacity,
    :max_guests,
    :visibility,
    :waitlist_enabled,
    :language,
    :ask_guest_names,
    :sender_id
  ]

  # ---------------------------------------------------------------------------
  # Reading
  # ---------------------------------------------------------------------------

  @spec get_project_series(Keila.Projects.Project.id(), term()) :: Series.t() | nil
  def get_project_series(project_id, id) do
    Repo.get_by(Series, project_id: project_id, id: id)
  rescue
    Ecto.Query.CastError -> nil
  end

  @spec get_series(term()) :: Series.t() | nil
  def get_series(nil), do: nil
  def get_series(id), do: Repo.get(Series, id)

  @doc "The source event of a series, if it still exists."
  @spec get_source(Series.t()) :: Event.t() | nil
  def get_source(%Series{source_event_id: nil}), do: nil
  def get_source(%Series{source_event_id: id}), do: Repo.get(Event, id)

  @doc "Occurrences of a series, ordered by date."
  @spec list_occurrences(Series.t()) :: [Event.t()]
  def list_occurrences(%Series{id: id}) do
    from(e in Event, where: e.series_id == ^id, order_by: [asc: e.occurrence_date])
    |> Repo.all()
  end

  @doc "Draft occurrences that have not been sent yet and lie in the future."
  @spec to_send(Series.t(), DateTime.t()) :: [Event.t()]
  def to_send(%Series{} = series, now \\ DateTime.utc_now()) do
    series
    |> list_occurrences()
    |> Enum.filter(fn event ->
      event.state == :draft and is_nil(event.invitations_sent_at) and
        DateTime.compare(event.starts_at, now) == :gt
    end)
  end

  # ---------------------------------------------------------------------------
  # Creating and changing
  # ---------------------------------------------------------------------------

  @doc """
  Turns an event into the first occurrence of a new series with the given
  rule and creates the occurrences up to the horizon.
  """
  @spec create_series(Event.t(), map()) ::
          {:ok, Series.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_series(%Event{series_id: id}, _params) when not is_nil(id),
    do: {:error, :already_in_series}

  def create_series(%Event{state: state}, _params) when state in [:cancelled, :archived],
    do: {:error, :event_closed}

  def create_series(%Event{} = event, params) do
    first_date = local_date(event)

    params =
      params
      |> Map.new(fn {key, value} -> {to_string(key), value} end)
      |> Map.merge(%{
        "project_id" => event.project_id,
        "source_event_id" => event.id,
        "first_date" => first_date
      })
      |> default_ordinal(first_date)

    Repo.transaction(fn ->
      current = from(e in Event, where: e.id == ^event.id, lock: "FOR UPDATE") |> Repo.one()

      if is_nil(current) or current.state in [:cancelled, :archived],
        do: Repo.rollback(:event_closed)

      if current.series_id, do: Repo.rollback(:already_in_series)

      with {:ok, series} <- params |> Series.creation_changeset() |> Repo.insert() do
        event
        |> Ecto.Changeset.change(series_id: series.id, occurrence_date: first_date)
        |> Repo.update!()

        series
      else
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
    |> tap(fn
      {:ok, series} -> generate(series)
      _ -> :ok
    end)
  end

  defp default_ordinal(%{"weekday_ordinal" => value} = params, _date)
       when value not in [nil, ""],
       do: params

  defp default_ordinal(params, date),
    do: Map.put(params, "weekday_ordinal", Recurrence.weekday_ordinal(date))

  @doc """
  Changes the rule of a series. Future draft occurrences without invitations
  that no longer match the rule are deleted; occurrences with invitations are
  kept. Missing occurrences are created.
  """
  @spec update_series(Series.t(), map()) :: {:ok, Series.t()} | {:error, Ecto.Changeset.t()}
  def update_series(%Series{} = series, params) do
    with {:ok, series} <- series |> Series.rule_changeset(params) |> Repo.update() do
      today = today(series)
      occurrences = list_occurrences(series)
      last = List.last(occurrences)
      through = if last, do: last.occurrence_date, else: today
      valid = series |> Recurrence.dates(through) |> MapSet.new()

      occurrences
      |> Enum.reject(&(&1.id == series.source_event_id))
      |> Enum.filter(&(Date.compare(&1.occurrence_date, today) == :gt))
      |> Enum.reject(&MapSet.member?(valid, &1.occurrence_date))
      |> Enum.filter(&deletable?/1)
      |> Enum.each(&Repo.delete!/1)

      generate(series)
      {:ok, series}
    end
  end

  @doc """
  Skips one occurrence: a draft without invitations is deleted, otherwise the
  occurrence is cancelled with a cancellation email. The date is not created
  again.
  """
  @spec skip_occurrence(Event.t(), Events.actor()) :: {:ok, Series.t()} | {:error, atom()}
  def skip_occurrence(%Event{series_id: nil}, _actor), do: {:error, :not_in_series}

  def skip_occurrence(%Event{} = event, actor) do
    Repo.transaction(fn ->
      :ok = remember_deleted(event)
      series = get_series(event.series_id)

      cond do
        event.id == series.source_event_id and deletable?(event) ->
          {:ok, _} = Events.cancel_event(event, actor, notify: false)

        deletable?(event) ->
          Repo.delete!(event)

        event.state in [:cancelled, :archived] ->
          :ok

        true ->
          {:ok, _} = Events.cancel_event(event, actor)
      end

      series
    end)
  end

  @doc """
  Records the date of a deleted occurrence as skipped, so that the
  generator does not create it again.
  """
  @spec remember_deleted(Event.t()) :: :ok
  def remember_deleted(%Event{series_id: nil}), do: :ok

  def remember_deleted(%Event{series_id: series_id, occurrence_date: date}) do
    from(s in Series,
      where: s.id == ^series_id and ^date not in s.skipped_dates,
      update: [set: [skipped_dates: fragment("array_append(?, ?)", s.skipped_dates, ^date)]]
    )
    |> Repo.update_all([])

    :ok
  end

  @doc """
  Makes `event` the source of its series and applies its content and times to
  the following occurrences. Drafts without invitations are changed
  directly. Occurrences with invitations are only changed with
  `update_invited: true`; their participants then get an update email.
  Returns the number of changed occurrences.
  """
  @spec apply_to_following(Event.t(), Events.actor(), keyword()) ::
          {:ok, non_neg_integer()} | {:error, atom()}
  def apply_to_following(event, actor, opts \\ [])
  def apply_to_following(%Event{series_id: nil}, _actor, _opts), do: {:error, :not_in_series}

  def apply_to_following(%Event{} = event, actor, opts) do
    update_invited? = Keyword.get(opts, :update_invited, false)
    series = get_series(event.series_id)

    series
    |> Ecto.Changeset.change(source_event_id: event.id)
    |> Repo.update!()

    count =
      series
      |> list_occurrences()
      |> Enum.filter(&(Date.compare(&1.occurrence_date, event.occurrence_date) == :gt))
      |> Enum.filter(&(&1.state in [:draft, :published]))
      |> Enum.filter(&(is_nil(&1.invitations_sent_at) or update_invited?))
      |> Enum.count(fn occurrence ->
        params = occurrence_params(event, occurrence.occurrence_date)

        case Events.update_event(occurrence, params, actor) do
          {:ok, updated} ->
            if updated.invitations_sent_at && updated.version != occurrence.version,
              do: Events.send_updates(updated, actor)

            true

          {:error, _} ->
            false
        end
      end)

    {:ok, count}
  end

  # ---------------------------------------------------------------------------
  # Generating occurrences
  # ---------------------------------------------------------------------------

  @doc """
  Creates the missing occurrences of a series from tomorrow up to its
  horizon. Safe to run again at any time. Returns the number of new
  occurrences.
  """
  @spec generate(Series.t(), Date.t() | nil) :: non_neg_integer()
  def generate(%Series{} = series, today \\ nil) do
    source = series.source_event_id && Repo.get(Event, series.source_event_id)

    if is_nil(source) do
      0
    else
      today = today || today(series, source)
      existing = series |> list_occurrences() |> MapSet.new(& &1.occurrence_date)
      skipped = MapSet.new(series.skipped_dates)

      series
      |> Recurrence.dates(Date.add(today, series.horizon_days))
      |> Enum.filter(&(Date.compare(&1, today) == :gt))
      |> Enum.reject(&(MapSet.member?(existing, &1) or MapSet.member?(skipped, &1)))
      |> Enum.count(&match?({:ok, _}, create_occurrence(series, source, &1)))
    end
  end

  @doc "Runs `generate/1` for all series. Used by the daily job."
  @spec generate_all() :: non_neg_integer()
  def generate_all do
    Series |> Repo.all() |> Enum.map(&generate/1) |> Enum.sum()
  end

  defp create_occurrence(series, source, date) do
    Repo.transaction(fn ->
      params = occurrence_params(source, date) |> Map.put("project_id", series.project_id)

      event =
        params
        |> Event.creation_changeset()
        |> Ecto.Changeset.put_change(:series_id, series.id)
        |> Ecto.Changeset.put_change(:occurrence_date, date)
        |> Ecto.Changeset.unique_constraint([:series_id, :occurrence_date])
        |> Repo.insert()
        |> case do
          {:ok, event} -> event
          {:error, changeset} -> Repo.rollback(changeset)
        end

      :ok = Reminders.copy_rules(source, event)
      contact_ids = invitee_contact_ids(source)

      if contact_ids != [] do
        case Events.add_participants(event, contact_ids, :system) do
          {:ok, _} -> :ok
          {:error, reason} -> Repo.rollback(reason)
        end
      end

      event
    end)
  end

  # Content, times and deadlines of `source`, moved to `date`.
  defp occurrence_params(%Event{} = source, %Date{} = date) do
    tz = source.time_zone
    starts_at = move(source.starts_at, source, date)

    source
    |> Map.take(@content_fields)
    |> Map.merge(%{
      starts_at: starts_at,
      ends_at: source.ends_at && move(source.ends_at, source, date),
      reply_deadline: source.reply_deadline && move(source.reply_deadline, source, date),
      change_deadline: source.change_deadline && move(source.change_deadline, source, date),
      time_zone: tz,
      # The ids stay, so that answers survive "apply to following".
      questions:
        Enum.map(source.questions, &Map.take(&1, [:id, :label, :kind, :options, :health_purpose]))
    })
    |> Map.new(fn {key, value} -> {to_string(key), value} end)
  end

  # Keeps the local distance of `datetime` to the source's start date, so
  # times stay the same local time on the new date.
  defp move(%DateTime{} = datetime, %Event{} = source, %Date{} = date) do
    tz = source.time_zone
    days = Date.diff(date, local_date(source))

    local =
      datetime
      |> DateTime.shift_zone!(tz)
      |> DateTime.to_naive()
      |> NaiveDateTime.add(days * 86_400, :second)

    case DateTime.from_naive(local, tz) do
      {:ok, moved} -> moved
      {:ambiguous, first, _second} -> first
      {:gap, _before, after_gap} -> after_gap
    end
    |> DateTime.shift_zone!("Etc/UTC")
  end

  # Invitees of the source: participants who were not removed and whose
  # contact still exists.
  defp invitee_contact_ids(%Event{id: event_id}) do
    from(p in Participant,
      where: p.event_id == ^event_id and not is_nil(p.contact_id),
      where: p.state != :cancelled_by_organiser,
      select: p.contact_id
    )
    |> Repo.all()
  end

  defp deletable?(%Event{} = event) do
    event.state == :draft and is_nil(event.invitations_sent_at) and
      not Repo.exists?(from(n in Notification, where: n.event_id == ^event.id))
  end

  defp today(%Series{} = series) do
    source = series.source_event_id && Repo.get(Event, series.source_event_id)
    today(series, source)
  end

  defp today(_series, %Event{time_zone: tz}), do: DateTime.now!(tz) |> DateTime.to_date()
  defp today(_series, nil), do: Date.utc_today()

  @doc "The local date of an event's start."
  @spec local_date(Event.t()) :: Date.t()
  def local_date(%Event{starts_at: starts_at, time_zone: tz}) do
    starts_at |> DateTime.shift_zone!(tz) |> DateTime.to_date()
  end
end
