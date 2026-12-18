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
  - A helper list with reminders switched on also reminds the people who
    signed up, once per day of their shifts, on the day before from 9:00 in
    the poll's time zone. `run_reminders/1` does that too.
  - `send_date_fixed/1` tells all invitees the chosen date, with a calendar
    file (ADR 0011).
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Polls
  alias Keila.Polls.{Notification, Participant, Poll, Vote}

  @reminder_hours 48
  @shift_reminder_from ~T[09:00:00]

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

    enqueue_new(fn ->
      Enum.map(uninvited(poll), fn participant ->
        id = insert_notification(poll, participant, :invitation)

        if id do
          participant |> Ecto.Changeset.change(invited_at: now) |> Repo.update!()
        end

        id
      end)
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
    |> Kernel.+(run_shift_reminders(now))
  end

  # Helper lists, closed ones too: signing up ends long before the last shift.
  defp run_shift_reminders(now) do
    from(p in Poll,
      where: p.kind == :helpers and p.state in [:open, :closed],
      where: p.reminders_enabled and not is_nil(p.sender_id),
      preload: :options
    )
    |> Repo.all()
    |> Enum.map(&write_shift_reminders(&1, now))
    |> Enum.sum()
  end

  defp write_shift_reminders(poll, now) do
    local = DateTime.shift_zone!(now, poll.time_zone)
    tomorrow = local |> DateTime.to_date() |> Date.add(1)
    shifts = shifts_on(poll, tomorrow)

    if shifts == [] or Time.compare(DateTime.to_time(local), @shift_reminder_from) == :lt do
      0
    else
      {:ok, count} =
        enqueue_new(fn ->
          poll
          |> sendable_query()
          |> where([p], p.id in subquery(signed_up(shifts)))
          |> Repo.all()
          |> Enum.map(fn participant ->
            key = "shift_reminder:#{participant.id}:#{Date.to_iso8601(tomorrow)}"
            insert_notification(poll, participant, :shift_reminder, key)
          end)
        end)

      count
    end
  end

  defp shifts_on(%Poll{options: options, time_zone: time_zone}, date) do
    options
    |> Enum.filter(
      &(&1.starts_at &&
          DateTime.to_date(DateTime.shift_zone!(&1.starts_at, time_zone)) == date)
    )
    |> Enum.sort_by(& &1.starts_at, DateTime)
  end

  defp signed_up(shifts) do
    ids = Enum.map(shifts, & &1.id)

    from(v in Vote,
      where: v.option_id in ^ids and v.answer == :yes and not is_nil(v.participant_id),
      select: v.participant_id
    )
  end

  @doc """
  The shifts a shift reminder is about: those of its day that the person is
  still signed up for. `poll` needs its options.
  """
  @spec reminder_shifts(Notification.t(), Poll.t(), Participant.t()) :: [Keila.Polls.Option.t()]
  def reminder_shifts(%Notification{dedupe_key: key}, %Poll{} = poll, participant) do
    date = key |> String.split(":") |> List.last() |> Date.from_iso8601!()
    answers = Polls.answers_of(participant)

    poll
    |> shifts_on(date)
    |> Enum.filter(&(Map.get(answers, to_string(&1.id)) == :yes))
  end

  defp write_reminders(poll) do
    due_at = reminder_due_at(poll)

    reminded =
      from(n in Notification,
        where: n.poll_id == ^poll.id and n.kind == :reminder,
        select: n.participant_id
      )

    {:ok, count} =
      enqueue_new(fn ->
        poll
        |> sendable_query()
        |> where([p], is_nil(p.answered_at) and p.invited_at <= ^due_at)
        |> where([p], p.id not in subquery(reminded))
        |> Repo.all()
        |> Enum.map(&insert_notification(poll, &1, :reminder))
      end)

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

        enqueue_new(fn ->
          poll
          |> manual_reminder_recipients(now)
          |> Enum.map(
            &insert_notification(poll, &1, :manual_reminder, prefix <> to_string(&1.id))
          )
        end)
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
  Each person gets the email once per chosen date. People who were told an
  earlier date get the email that says the date has changed. Returns the
  number of emails.
  """
  @spec send_date_fixed(Poll.t()) :: {:ok, non_neg_integer()} | {:error, atom()}
  def send_date_fixed(%Poll{} = poll) do
    cond do
      is_nil(poll.chosen_option_id) ->
        {:error, :no_chosen_option}

      is_nil(poll.sender_id) ->
        {:error, :no_sender}

      true ->
        key = date_fixed_prefix(poll)
        told = told_other_date(poll, key)

        enqueue_new(fn ->
          poll
          |> date_fixed_recipients()
          |> Enum.map(fn participant ->
            kind = if participant.id in told, do: :date_changed, else: :date_fixed
            insert_notification(poll, participant, kind, key <> to_string(participant.id))
          end)
        end)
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

  def still_applies?(%Notification{kind: :shift_reminder} = notification, poll, participant) do
    poll.reminders_enabled and poll.state != :archived and
      Enum.any?(
        reminder_shifts(notification, Repo.preload(poll, :options), participant),
        &(DateTime.compare(&1.starts_at, DateTime.utc_now()) == :gt)
      )
  end

  # The email is only sent for the date that is still the chosen one, and only
  # from the latest time it was chosen.
  def still_applies?(%Notification{kind: kind, dedupe_key: key}, poll, _participant)
      when kind in [:date_fixed, :date_changed],
      do: not is_nil(poll.chosen_option_id) and String.starts_with?(key, date_fixed_prefix(poll))

  # Key prefix of the date emails: `date_fixed:<option>:r<round>:`. A round
  # starts each time a different date is chosen, so going from A to B and back
  # to A sends A again, while sending twice for the same choice sends nothing
  # new. Keys without a round (before rounds existed) count as round 0.
  defp date_fixed_prefix(%Poll{id: poll_id, chosen_option_id: option_id}) do
    # Rounds are created one after another under the lock of the poll, so the
    # newest email belongs to the latest round.
    latest =
      from(n in Notification,
        where: n.poll_id == ^poll_id and n.kind in [:date_fixed, :date_changed],
        order_by: [desc: n.id],
        limit: 1,
        select: n.dedupe_key
      )
      |> Repo.one()

    round =
      case latest && parse_date_key(latest) do
        nil -> 1
        {round, option} -> if option == to_string(option_id), do: round, else: round + 1
      end

    "date_fixed:#{option_id}:r#{round}:"
  end

  defp parse_date_key(key) do
    case String.split(key, ":") do
      ["date_fixed", option, "r" <> round, _participant] -> {String.to_integer(round), option}
      ["date_fixed", option, _participant] -> {0, option}
    end
  end

  # Participants who were sent a different date. An email for an earlier
  # date that is still pending is skipped by the worker, so it does not count.
  defp told_other_date(%Poll{id: poll_id}, current_key) do
    pattern = current_key <> "%"

    from(n in Notification,
      where:
        n.poll_id == ^poll_id and n.kind in [:date_fixed, :date_changed] and
          n.state == :sent and not like(n.dedupe_key, ^pattern),
      select: n.participant_id,
      distinct: true
    )
    |> Repo.all()
    |> MapSet.new()
  end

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
    |> Repo.insert!(on_conflict: :nothing, conflict_target: :dedupe_key)
    |> Map.fetch!(:id)
  end

  defp enqueue_new(write_notifications) do
    Repo.transaction(
      fn ->
        ids = write_notifications.() |> Enum.reject(&is_nil/1)

        ids
        |> Enum.chunk_every(500)
        |> Enum.each(fn batch ->
          batch
          |> Enum.map(&Keila.Polls.NotificationWorker.new(%{"notification_id" => &1}))
          |> Oban.insert_all()
        end)

        length(ids)
      end,
      timeout: :timer.minutes(5)
    )
  end
end
