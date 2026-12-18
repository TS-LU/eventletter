defmodule Keila.Events.Reminders do
  @moduledoc """
  Reminder rules and their delivery (ADR 0006).

  A periodic job (`Keila.Events.ReminderWorker`) calls `run/1`. For every
  enabled rule of a published event whose time has come, it writes one
  `:reminder` notification per qualifying participant into the outbox. The
  dedupe key `reminder:<rule>:<participant>` makes repeated runs safe, and
  because the due time is computed from the current event data, moving an
  event moves its reminders.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Events
  alias Keila.Events.{Event, EventType, Notification, Participant, ReminderRule}

  # ---------------------------------------------------------------------------
  # Rules
  # ---------------------------------------------------------------------------

  @doc "Rules of an event type or an event, ordered by kind and offset."
  @spec list_rules(EventType.t() | Event.t()) :: [ReminderRule.t()]
  def list_rules(%EventType{id: id}), do: rules_query(:type_id, id) |> Repo.all()
  def list_rules(%Event{id: id}), do: rules_query(:event_id, id) |> Repo.all()

  defp rules_query(field, id) do
    from(r in ReminderRule,
      where: field(r, ^field) == ^id,
      order_by: [asc: r.kind, desc: r.offset_hours, asc: r.id]
    )
  end

  @doc "Adds a rule to an event type or an event."
  @spec add_rule(EventType.t() | Event.t(), map()) ::
          {:ok, ReminderRule.t()} | {:error, Ecto.Changeset.t()}
  def add_rule(owner, params) do
    params
    |> Map.new(fn {key, value} -> {to_string(key), value} end)
    |> Map.merge(owner_params(owner))
    |> ReminderRule.creation_changeset()
    |> Repo.insert()
  end

  defp owner_params(%EventType{} = type),
    do: %{"project_id" => type.project_id, "type_id" => type.id}

  defp owner_params(%Event{} = event),
    do: %{"project_id" => event.project_id, "event_id" => event.id}

  @doc "Returns the rule with the given id if it belongs to the owner."
  @spec get_rule(EventType.t() | Event.t(), term()) :: ReminderRule.t() | nil
  def get_rule(owner, rule_id) do
    owner
    |> list_rules()
    |> Enum.find(&(to_string(&1.id) == to_string(rule_id)))
  end

  @doc "Deletes a rule of an event type or an event."
  @spec delete_rule(EventType.t() | Event.t(), term()) :: :ok | {:error, :not_found}
  def delete_rule(owner, rule_id) do
    case get_rule(owner, rule_id) do
      nil ->
        {:error, :not_found}

      rule ->
        Repo.delete!(rule)
        :ok
    end
  end

  @doc "Switches a rule of an event on or off."
  @spec set_enabled(Event.t(), term(), boolean()) ::
          {:ok, ReminderRule.t()} | {:error, :not_found}
  def set_enabled(%Event{} = event, rule_id, enabled?) do
    case get_rule(event, rule_id) do
      nil -> {:error, :not_found}
      rule -> rule |> ReminderRule.enabled_changeset(enabled?) |> Repo.update()
    end
  end

  @doc """
  Copies the rules of an event type, or of another event, into `event`.
  Switched-off rules of an event are copied as switched off.
  """
  @spec copy_rules(EventType.t() | Event.t(), Event.t()) :: :ok
  def copy_rules(from, %Event{} = event) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    rows =
      from
      |> list_rules()
      |> Enum.map(fn rule ->
        %{
          project_id: event.project_id,
          event_id: event.id,
          kind: rule.kind,
          offset_hours: rule.offset_hours,
          only_open: rule.only_open,
          enabled: rule.enabled,
          inserted_at: now,
          updated_at: now
        }
      end)

    if rows != [], do: Repo.insert_all(ReminderRule, rows)
    :ok
  end

  # ---------------------------------------------------------------------------
  # Planning
  # ---------------------------------------------------------------------------

  @doc """
  The time a rule is due for an event: `offset_hours` before the start or
  before the reply deadline. `nil` if the event has no reply deadline.
  """
  @spec due_at(ReminderRule.t(), Event.t()) :: DateTime.t() | nil
  def due_at(%ReminderRule{} = rule, %Event{} = event) do
    case anchor(rule, event) do
      nil -> nil
      anchor -> DateTime.add(anchor, -rule.offset_hours * 3600, :second)
    end
  end

  defp anchor(%ReminderRule{kind: :before_event}, %Event{starts_at: starts_at}), do: starts_at

  defp anchor(%ReminderRule{kind: :before_deadline}, %Event{reply_deadline: deadline}),
    do: deadline

  @doc """
  The reminders of an event as shown to organisers: for each rule its due
  time, the number of participants it would go to now and the number of
  reminders already written.
  """
  @spec planned(Event.t()) :: [map()]
  def planned(%Event{} = event) do
    event
    |> list_rules()
    |> Enum.map(fn rule ->
      %{
        rule: rule,
        due_at: due_at(rule, event),
        recipients: rule |> recipients_query(event) |> select([p], count(p.id)) |> Repo.one(),
        sent: sent_count(rule)
      }
    end)
  end

  defp sent_count(%ReminderRule{id: id}) do
    from(n in Notification, where: n.reminder_rule_id == ^id, select: count(n.id))
    |> Repo.one()
  end

  # ---------------------------------------------------------------------------
  # Delivery
  # ---------------------------------------------------------------------------

  @doc """
  Writes reminder notifications for all rules that are due at `now` and
  queues them. Returns the number of new notifications.

  A rule is due once its due time has passed and as long as its anchor (start
  or reply deadline) lies in the future. Only published events are
  considered.
  """
  @spec run(DateTime.t()) :: non_neg_integer()
  def run(now \\ DateTime.utc_now()) do
    candidates =
      from(r in ReminderRule,
        join: e in Event,
        on: e.id == r.event_id,
        where: r.enabled and e.state == :published,
        where:
          (r.kind == :before_event and e.starts_at > ^now) or
            (r.kind == :before_deadline and e.reply_deadline > ^now),
        select: {r, e}
      )
      |> Repo.all()

    candidates
    |> Enum.filter(fn {rule, event} -> DateTime.compare(due_at(rule, event), now) != :gt end)
    |> Enum.map(fn {rule, event} -> write_notifications(rule, event) end)
    |> Enum.sum()
  end

  defp write_notifications(rule, event) do
    participants = rule |> recipients_query(event) |> Repo.all()

    # Eventletter: written and queued together, a stop in between leaves nothing behind
    {:ok, count} =
      Repo.transaction(
        fn ->
          count = insert_reminders(rule, event, participants)
          if count > 0, do: Events.enqueue_pending_notifications(event)
          count
        end,
        timeout: :timer.minutes(5)
      )

    count
  end

  defp insert_reminders(rule, event, participants) do
    Enum.count(participants, fn participant ->
      %{
        project_id: event.project_id,
        event_id: event.id,
        participant_id: participant.id,
        kind: :reminder,
        event_version: event.version,
        reminder_rule_id: rule.id
      }
      |> Notification.creation_changeset()
      |> Repo.insert(on_conflict: :nothing, conflict_target: :dedupe_key)
      |> inserted?()
    end)
  end

  # With `on_conflict: :nothing`, an existing row comes back without an id.
  defp inserted?({:ok, %Notification{id: id}}) when not is_nil(id), do: true
  defp inserted?(_result), do: false

  # Participants a rule goes to: invited before the rule was due, still a
  # contact, not unsubscribed, not declined or removed, and without a reply
  # for `only_open` rules. People invited only after the due time get no
  # reminder, so a reminder never follows right after the invitation.
  defp recipients_query(%ReminderRule{} = rule, %Event{id: event_id} = event) do
    invited =
      from(n in Notification,
        where: n.event_id == ^event_id and n.kind in [:invitation, :confirmation],
        select: n.participant_id
      )
      |> then(fn query ->
        case due_at(rule, event) do
          nil -> query
          due_at -> where(query, [n], n.inserted_at <= ^due_at)
        end
      end)

    query =
      from(p in Participant,
        join: c in assoc(p, :contact),
        where: p.event_id == ^event_id,
        where: c.status == :active,
        where: p.state not in [:declined, :cancelled_by_organiser],
        where: p.id in subquery(invited)
      )

    if rule.only_open, do: where(query, [p], is_nil(p.replied_at)), else: query
  end

  # ---------------------------------------------------------------------------
  # Manual reminders (ADR 0009, step 2)
  # ---------------------------------------------------------------------------

  @manual_prefix "reminder:manual:"

  @doc """
  Participants a manual reminder goes to at `now`: invited, still a contact,
  not unsubscribed, without a reply, and not reminded by hand on the same
  day (UTC). Only for published events.
  """
  @spec manual_recipients(Event.t(), DateTime.t()) :: [Participant.t()]
  def manual_recipients(%Event{} = event, now \\ DateTime.utc_now()) do
    if event.state == :published do
      event |> manual_recipients_query(now) |> Repo.all()
    else
      []
    end
  end

  @doc "Whether `manual_recipients/2` has anybody, without reading them."
  @spec manual_recipients?(Event.t(), DateTime.t()) :: boolean()
  def manual_recipients?(%Event{state: :published} = event, now) do
    event
    |> manual_recipients_query(now)
    |> exclude(:preload)
    |> exclude(:order_by)
    |> Repo.exists?()
  end

  def manual_recipients?(_event, _now), do: false

  @doc """
  Writes a manual reminder for every participant from
  `manual_recipients/2` and queues them. Returns the number of reminders.
  """
  @spec remind_now(Event.t(), DateTime.t()) :: {:ok, non_neg_integer()} | {:error, term()}
  def remind_now(%Event{} = event, now \\ DateTime.utc_now()) do
    if event.state != :published do
      {:error, :event_closed}
    else
      {:ok, count} =
        Repo.transaction(
          fn ->
            count =
              event
              |> manual_recipients(now)
              |> Enum.count(fn participant ->
                %{
                  project_id: event.project_id,
                  event_id: event.id,
                  participant_id: participant.id,
                  kind: :reminder,
                  event_version: event.version,
                  dedupe_key: manual_key(participant, now)
                }
                |> Notification.creation_changeset()
                |> Repo.insert(on_conflict: :nothing, conflict_target: :dedupe_key)
                |> inserted?()
              end)

            if count > 0, do: Events.enqueue_pending_notifications(event)
            count
          end,
          timeout: :timer.minutes(5)
        )

      {:ok, count}
    end
  end

  defp manual_key(participant, now),
    do:
      @manual_prefix <> Date.to_iso8601(DateTime.to_date(now)) <> ":" <> to_string(participant.id)

  defp manual_key?(key) when is_binary(key), do: String.starts_with?(key, @manual_prefix)
  defp manual_key?(_key), do: false

  defp manual_recipients_query(%Event{id: event_id}, now) do
    invited =
      from(n in Notification,
        where: n.event_id == ^event_id and n.kind in [:invitation, :confirmation],
        select: n.participant_id
      )

    reminded_today =
      from(n in Notification,
        where: n.event_id == ^event_id and n.kind == :reminder,
        where:
          like(n.dedupe_key, ^(@manual_prefix <> Date.to_iso8601(DateTime.to_date(now)) <> ":%")),
        select: n.participant_id
      )

    from(p in Participant,
      join: c in assoc(p, :contact),
      where: p.event_id == ^event_id,
      where: c.status == :active,
      where: p.state not in [:declined, :cancelled_by_organiser],
      where: is_nil(p.replied_at),
      where: p.id in subquery(invited),
      where: p.id not in subquery(reminded_today),
      order_by: [asc: c.last_name, asc: c.first_name, asc: c.email],
      preload: [contact: c]
    )
  end

  @doc """
  Checks just before sending that a reminder still applies: the rule exists
  and is enabled, and for `only_open` rules the participant has not replied.
  """
  @spec still_applies?(Notification.t(), Participant.t()) :: boolean()
  @spec still_applies?(Notification.t(), Participant.t(), Event.t() | nil) :: boolean()
  def still_applies?(notification, participant, event \\ nil)
  def still_applies?(%Notification{kind: kind}, _participant, _) when kind != :reminder, do: true

  def still_applies?(%Notification{reminder_rule_id: nil, dedupe_key: key}, participant, _) do
    manual_key?(key) and is_nil(participant.replied_at)
  end

  def still_applies?(
        %Notification{reminder_rule_id: rule_id},
        %Participant{} = participant,
        event
      ) do
    with %ReminderRule{enabled: true} = rule <- Repo.get(ReminderRule, rule_id),
         %Event{} = current <- event || Repo.get(Event, participant.event_id),
         %DateTime{} = until_at <- anchor(rule, current) do
      DateTime.compare(DateTime.utc_now(), until_at) == :lt and
        (not rule.only_open or is_nil(participant.replied_at))
    else
      _ -> false
    end
  end
end
