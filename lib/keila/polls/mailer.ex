defmodule Keila.Polls.Mailer do
  @moduledoc """
  Invitations and reminders of date polls (ADR 0007, step 3).

  Both go through the poll outbox (`Keila.Polls.Notification`) and
  `Keila.Polls.NotificationWorker`, which hands each email to Keila's
  transactional pipeline like event emails, with the same sender rate
  limits. One email per person; unsubscribed contacts are skipped.

  - `send_invitations/1` invites everyone who has not been invited yet.
  - `run_reminders/1` is called every 15 minutes by the event reminder job.
    A poll with reminders switched on and a closing time sends one reminder
    48 hours before closing to everyone who was invited before that and
    has not answered.
  - `remind_now/2` sends the reminder by hand to everyone invited without an
    answer, at most once per person and day (ADR 0011).
  - `send_date_fixed/1` tells all invitees the chosen date, with a calendar
    file (ADR 0011).
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Polls
  alias Keila.Polls.{Notification, Participant, Poll}

  @reminder_hours 48

  @doc "Hours before closing at which the reminder goes out."
  def reminder_hours, do: @reminder_hours

  @doc "Participants who would get an invitation now."
  @spec uninvited(Poll.t()) :: [Participant.t()]
  def uninvited(%Poll{} = poll) do
    poll |> sendable_query() |> where([p], is_nil(p.invited_at)) |> Repo.all()
  end

  @doc """
  Sends the invitation to every participant who has not been invited yet.
  The poll must be open and have a sender.
  """
  @spec send_invitations(Poll.t()) :: {:ok, non_neg_integer()} | {:error, atom()}
  def send_invitations(%Poll{} = poll) do
    cond do
      not Polls.accepts_answers?(poll) -> {:error, :poll_not_open}
      is_nil(poll.sender_id) -> {:error, :no_sender}
      true -> do_send_invitations(poll)
    end
  end

  defp do_send_invitations(poll) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.transaction(fn ->
      participants = uninvited(poll)

      Enum.each(participants, fn participant ->
        insert_notification(poll, participant, :invitation)
        participant |> Ecto.Changeset.change(invited_at: now) |> Repo.update!()
      end)

      length(participants)
    end)
    |> tap(fn
      {:ok, count} when count > 0 -> enqueue_pending(poll)
      _ -> :ok
    end)
  end

  @doc "When the reminder of a poll is due, or `nil` if it has none."
  @spec reminder_due_at(Poll.t()) :: DateTime.t() | nil
  def reminder_due_at(%Poll{reminders_enabled: true, closes_at: %DateTime{} = closes_at}),
    do: DateTime.add(closes_at, -@reminder_hours * 3600, :second)

  def reminder_due_at(_poll), do: nil

  @doc """
  Writes reminders for all polls whose reminder is due at `now` and queues
  them. Returns the number of reminders.
  """
  @spec run_reminders(DateTime.t()) :: non_neg_integer()
  def run_reminders(now \\ DateTime.utc_now()) do
    from(p in Poll,
      where: p.state == :open and p.reminders_enabled and not is_nil(p.sender_id),
      where: p.closes_at > ^now and p.closes_at <= ^DateTime.add(now, @reminder_hours * 3600),
      preload: :options
    )
    |> Repo.all()
    |> Enum.map(&write_reminders/1)
    |> Enum.sum()
  end

  defp write_reminders(poll) do
    due_at = reminder_due_at(poll)

    count =
      poll
      |> sendable_query()
      |> where([p], is_nil(p.answered_at) and p.invited_at <= ^due_at)
      |> Repo.all()
      |> Enum.count(&insert_notification(poll, &1, :reminder))

    if count > 0, do: enqueue_pending(poll)
    count
  end

  @doc """
  People who get a reminder from `remind_now/2`: invited, with an active
  contact, without an answer and not reminded by hand on the same day (UTC).
  Empty while the poll does not take answers.
  """
  @spec manual_reminder_recipients(Poll.t(), DateTime.t()) :: [Participant.t()]
  def manual_reminder_recipients(%Poll{} = poll, now \\ DateTime.utc_now()) do
    if Polls.accepts_answers?(poll, now) do
      prefix = manual_prefix(now)

      reminded_today =
        from(n in Notification,
          where: n.poll_id == ^poll.id and n.kind == :manual_reminder,
          where: like(n.dedupe_key, ^(prefix <> "%")),
          select: n.participant_id
        )

      poll
      |> sendable_query()
      |> where([p], is_nil(p.answered_at) and not is_nil(p.invited_at))
      |> where([p], p.id not in subquery(reminded_today))
      |> Repo.all()
    else
      []
    end
  end

  @doc """
  Sends the reminder now to everyone from `manual_reminder_recipients/2`.
  Returns the number of reminders.
  """
  @spec remind_now(Poll.t(), DateTime.t()) :: {:ok, non_neg_integer()} | {:error, atom()}
  def remind_now(%Poll{} = poll, now \\ DateTime.utc_now()) do
    cond do
      not Polls.accepts_answers?(poll, now) ->
        {:error, :poll_not_open}

      is_nil(poll.sender_id) ->
        {:error, :no_sender}

      true ->
        prefix = manual_prefix(now)

        count =
          poll
          |> manual_reminder_recipients(now)
          |> Enum.count(
            &insert_notification(poll, &1, :manual_reminder, prefix <> to_string(&1.id))
          )

        if count > 0, do: enqueue_pending(poll)
        {:ok, count}
    end
  end

  defp manual_prefix(now),
    do: "manual_reminder:" <> Date.to_iso8601(DateTime.to_date(now)) <> ":"

  @doc """
  People who are told the chosen date: everyone invited with an active
  contact.
  """
  @spec date_fixed_recipients(Poll.t()) :: [Participant.t()]
  def date_fixed_recipients(%Poll{} = poll),
    do: poll |> sendable_query() |> where([p], not is_nil(p.invited_at)) |> Repo.all()

  @doc """
  Tells all invitees the chosen date of a closed poll, with a calendar file.
  Each person gets the email once per chosen date. Returns the number of
  emails.
  """
  @spec send_date_fixed(Poll.t()) :: {:ok, non_neg_integer()} | {:error, atom()}
  def send_date_fixed(%Poll{} = poll) do
    cond do
      is_nil(poll.chosen_option_id) ->
        {:error, :no_chosen_option}

      is_nil(poll.sender_id) ->
        {:error, :no_sender}

      true ->
        key = "date_fixed:#{poll.chosen_option_id}:"

        count =
          poll
          |> date_fixed_recipients()
          |> Enum.count(&insert_notification(poll, &1, :date_fixed, key <> to_string(&1.id)))

        if count > 0, do: enqueue_pending(poll)
        {:ok, count}
    end
  end

  @doc """
  Checks just before sending that the email still applies: the poll takes
  answers, and a reminder goes only to people who have not answered.
  """
  @spec still_applies?(Notification.t(), Poll.t(), Participant.t()) :: boolean()
  def still_applies?(%Notification{kind: :invitation}, poll, _participant),
    do: Polls.accepts_answers?(poll)

  def still_applies?(%Notification{kind: :reminder}, poll, participant),
    do:
      Polls.accepts_answers?(poll) and poll.reminders_enabled and is_nil(participant.answered_at)

  def still_applies?(%Notification{kind: :manual_reminder}, poll, participant),
    do: Polls.accepts_answers?(poll) and is_nil(participant.answered_at)

  # The email is only sent for the date that is still the chosen one.
  def still_applies?(%Notification{kind: :date_fixed, dedupe_key: key}, poll, _participant),
    do:
      not is_nil(poll.chosen_option_id) and
        String.starts_with?(key, "date_fixed:#{poll.chosen_option_id}:")

  # Participants with an active contact.
  defp sendable_query(%Poll{id: poll_id}) do
    from(p in Participant,
      join: c in assoc(p, :contact),
      where: p.poll_id == ^poll_id and c.status == :active,
      order_by: [asc: p.inserted_at, asc: p.id]
    )
  end

  defp insert_notification(poll, participant, kind, dedupe_key \\ nil) do
    %{
      project_id: poll.project_id,
      poll_id: poll.id,
      participant_id: participant.id,
      kind: kind,
      dedupe_key: dedupe_key
    }
    |> Notification.creation_changeset()
    |> Repo.insert(on_conflict: :nothing, conflict_target: :dedupe_key)
    |> case do
      {:ok, %Notification{id: id}} when not is_nil(id) -> true
      _ -> false
    end
  end

  defp enqueue_pending(%Poll{id: poll_id}) do
    from(n in Notification, where: n.poll_id == ^poll_id and n.state == :pending, select: n.id)
    |> Repo.all()
    |> Enum.map(&Keila.Polls.NotificationWorker.new(%{"notification_id" => &1}))
    |> Oban.insert_all()

    :ok
  end
end
