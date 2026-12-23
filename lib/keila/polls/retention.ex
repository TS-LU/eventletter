defmodule Keila.Polls.Retention do
  @moduledoc """
  Deletes the people and the answers of a poll some months after its end. Each
  project sets its own period (`poll_retention_months`). New projects start with
  twelve months; without a period, nothing is deleted.

  The period starts

    * when the poll was closed or its time to answer was over, whichever came
      first. A poll past its closing time stays `:open` until somebody closes it.
    * at the last answer, if the poll runs without an end; while nobody has
      answered, at the last invitation or when the poll was opened. An anonymous
      poll has no such time that could be used, so it has to be closed first.
    * for a helper list not before its last shift, because the list is needed
      until then.

  What stays is the poll with its options, the chosen date and the numbers that
  could be shown before (see `Keila.Polls.counted_option_ids/1`), in
  `final_counts`. A poll that is still running is closed.

  Open date polls have their own period, see `Keila.Polls.Open`.
  """
  use Keila.Repo
  require Logger

  alias Keila.Mailings.MessageContent
  alias Keila.Polls
  alias Keila.Polls.{NoticeMark, Notification, OpenSettings, Option, Participant, Poll, Vote}
  alias Keila.ProjectSettings.Settings

  @default_months 12
  @max_months 120
  # The job runs once a day
  @overdue_after 2 * 24 * 3600

  @doc "The period of a new project."
  @spec default_months() :: pos_integer()
  def default_months, do: @default_months

  @doc "The longest period a project can set."
  @spec max_months() :: pos_integer()
  def max_months, do: @max_months

  @doc """
  The period of the project and from when on the people and the answers of the
  poll are deleted. The time is `nil` while the period has not begun. `nil`
  without a period, for drafts, for open date polls and after the deletion.
  """
  @spec status(Poll.t()) :: %{months: pos_integer(), delete_after: DateTime.t() | nil} | nil
  def status(%Poll{id: id}) do
    from(q in subquery(ends()), where: q.id == ^id) |> Repo.one() |> with_delete_after()
  end

  defp with_delete_after(nil), do: nil

  defp with_delete_after(%{months: months, ended_at: ended_at}),
    do: %{months: months, delete_after: ended_at && DateTime.shift(ended_at, month: months)}

  # Every poll that a period applies to, with its end
  defp ends do
    last_answer =
      from(a in Participant,
        where: a.poll_id == parent_as(:poll).id,
        select: max(a.answered_at)
      )

    last_invitation =
      from(i in Participant,
        where: i.poll_id == parent_as(:poll).id,
        select: max(i.invited_at)
      )

    # Empty for everything but a helper list
    last_shift =
      from(o in Option,
        where: o.poll_id == parent_as(:poll).id and parent_as(:poll).kind == :helpers,
        select: max(coalesce(o.ends_at, o.starts_at))
      )

    ended =
      from(p in Poll,
        as: :poll,
        join: s in Settings,
        on: s.project_id == p.project_id,
        left_join: o in OpenSettings,
        on: o.poll_id == p.id,
        where: p.state != :draft and is_nil(p.answers_deleted_at) and is_nil(o.id),
        where: not is_nil(s.poll_retention_months),
        select: %{
          id: p.id,
          months: s.poll_retention_months,
          ended_at:
            fragment(
              "coalesce(least(?, ?), CASE WHEN ? THEN NULL ELSE coalesce(?, greatest(?, ?)) END)",
              p.closes_at,
              p.closed_at,
              p.anonymous,
              subquery(last_answer),
              subquery(last_invitation),
              p.opened_at
            ),
          last_shift: fragment("?", subquery(last_shift))
        }
      )

    from(e in subquery(ended),
      select: %{
        id: e.id,
        months: e.months,
        ended_at:
          type(
            fragment(
              "CASE WHEN ? > ? THEN ? ELSE ? END",
              e.last_shift,
              e.ended_at,
              e.last_shift,
              e.ended_at
            ),
            :utc_datetime
          )
      }
    )
  end

  defp due(time) do
    time = DateTime.truncate(time, :second)

    from(q in subquery(ends()),
      where:
        fragment("? + make_interval(months => ?)", q.ended_at, q.months) <=
          type(^time, :utc_datetime),
      order_by: q.id,
      select: q.id
    )
  end

  @doc """
  Deletes the people and the answers of all polls whose period is over. A poll
  that fails is logged, does not hold up the others and is tried again by the
  next run. Returns the number of polls whose answers were deleted.
  """
  @spec purge(DateTime.t()) :: non_neg_integer()
  def purge(now \\ DateTime.utc_now()),
    do: now |> due() |> Repo.all() |> Enum.count(&purge_poll(&1, now))

  defp purge_poll(poll_id, now) do
    {:ok, deleted?} =
      Repo.transaction(fn ->
        # Waits for an answer that is just being saved, then looks again: it can
        # have moved the end, and the project can have changed its period.
        poll = Repo.one(from(p in Poll, where: p.id == ^poll_id, lock: "FOR UPDATE"))
        due? = Repo.exists?(from(q in subquery(due(now)), where: q.id == ^poll_id))

        if poll && due?, do: delete_answers(poll, DateTime.truncate(now, :second))
        poll != nil and due?
      end)

    deleted?
  rescue
    # Only the kind of error: its message could hold data of a person.
    error ->
      Logger.error(
        "Answers of the poll #{poll_id} could not be deleted: #{inspect(error.__struct__)}"
      )

      false
  end

  defp delete_answers(poll, now) do
    # Closed first: an anonymous poll is only counted when nobody can answer it
    # any more.
    poll =
      if poll.state == :open,
        do:
          poll
          |> Poll.state_changeset(%{state: :closed, closed_at: poll.closes_at || now})
          |> Repo.update!(),
        else: poll

    counts = Map.fetch!(Polls.participant_counts([poll]), poll.id)

    invited_answered =
      from(p in Participant,
        where: p.poll_id == ^poll.id and not is_nil(p.contact_id),
        where: not is_nil(p.invited_at) and not is_nil(p.answered_at)
      )
      |> Repo.aggregate(:count)

    final = %{
      "total" => counts.total,
      "invited" => counts.invited,
      "answered" => counts.answered,
      "invited_answered" => invited_answered,
      "options" => Polls.totals(poll)
    }

    # The emails keep their row, but no longer tell who was invited or reminded.
    from(n in Notification,
      where: n.poll_id == ^poll.id and not is_nil(n.message_id),
      select: n.message_id
    )
    |> MessageContent.with_ids()
    |> MessageContent.erase()

    # The list of the emails goes with the people.
    Repo.delete_all(from(v in Vote, where: v.poll_id == ^poll.id))
    Repo.delete_all(from(p in Participant, where: p.poll_id == ^poll.id))
    Repo.delete_all(from(m in NoticeMark, where: m.poll_id == ^poll.id))

    poll |> change(answers_deleted_at: now, final_counts: final) |> Repo.update!()
  end

  @doc "The number of polls whose answers had to be deleted two days ago."
  @spec overdue_count(DateTime.t(), keyword()) :: non_neg_integer()
  def overdue_count(now \\ DateTime.utc_now(), opts \\ []) do
    now
    |> DateTime.add(-@overdue_after, :second)
    |> due()
    |> exclude(:order_by)
    |> Repo.aggregate(:count, opts)
  end
end
