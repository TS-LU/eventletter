defmodule Keila.Polls do
  @moduledoc """
  Polls (ADR 0007, ADR 0029): date polls, votes, choices and helper lists.

  Organisers propose up to 20 options. Invited contacts answer each one with
  `yes`, `maybe` or `no` (in the other kinds: chosen or not) through a
  personal, signed link (see
  `Keila.PersonalLinks`). Answers can be changed until the poll closes.

  ## Anonymous polls

  In an anonymous poll, `poll_participants.answered_at` records that a person
  answered, but the votes carry no participant id. They carry a `ballot_key`
  instead: an HMAC of the participant id with a key derived from
  `SECRET_KEY_BASE`. The person can change their own answers through their
  link, while the database alone does not tell who answered what.

  For that to hold, the votes must not say when they were cast either. Their
  times are the time the poll was created, and each answer writes all votes of
  the poll anew in random order, so that neither their numbers, their place in
  the table nor the writing transaction point to one person. The personal link
  is not stored in the emails (`Keila.Polls.AnswerLink`), and queries with a
  ballot key are not logged.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Contacts.Contact
  alias Keila.Mailings.MessageContent
  alias Keila.PersonalLinks
  alias Keila.Polls.{NoticeMark, Open, OpenResponse, OpenVote, Option, Participant, Poll, Vote}

  # Fewer answers than this are not counted in an anonymous poll
  @min_anonymous_answers 3

  @link_purpose "poll-answer"
  @ballot_purpose "poll-ballot"
  @ballot_fields [
    :poll_id,
    :option_id,
    :participant_id,
    :ballot_key,
    :answer,
    :inserted_at,
    :updated_at
  ]

  # ---------------------------------------------------------------------------
  # Polls
  # ---------------------------------------------------------------------------

  @doc """
  Lists the polls of a project: drafts first, then newest first. Archived
  polls are left out unless `archived: true` is given; then only archived
  polls are returned.
  """
  @spec list_project_polls(Keila.Projects.Project.id(), keyword()) :: [Poll.t()]
  def list_project_polls(project_id, opts \\ []) do
    query =
      from(p in Poll,
        where: p.project_id == ^project_id,
        # The state `draft` is stored as 0 (see Keila.Polls.Poll).
        order_by: [desc: fragment("? = 0", p.state), desc: p.inserted_at, desc: p.id],
        preload: :options
      )

    if Keyword.get(opts, :archived, false),
      do: query |> where([p], p.state == :archived) |> Repo.all(),
      else: query |> where([p], p.state != :archived) |> Repo.all()
  end

  @doc """
  Number of participants, of those invited and of those who answered, per poll
  id, also after their deletion (see `Keila.Polls.Retention`). An open date poll
  has no participants, only answers; their number is `nil` when they were deleted
  and no number was kept (see `Keila.Polls.Open.answer_counts/2`).
  """
  @spec participant_counts([Poll.t()]) :: %{
          Poll.id() => %{
            total: non_neg_integer(),
            invited: non_neg_integer(),
            answered: non_neg_integer() | nil
          }
        }
  def participant_counts(polls) do
    ids = Enum.map(polls, & &1.id)

    counts =
      from(p in Participant,
        where: p.poll_id in ^ids and not is_nil(p.contact_id),
        group_by: p.poll_id,
        select: {p.poll_id, count(p.id), count(p.invited_at), count(p.answered_at)}
      )
      |> Repo.all()
      |> Map.new(fn {id, total, invited, answered} ->
        {id, %{total: total, invited: invited, answered: answered}}
      end)

    open =
      Map.new(Open.answer_counts(polls), fn {id, answered} ->
        {id, %{total: 0, invited: 0, answered: answered}}
      end)

    final =
      for %Poll{final_counts: %{} = final} = poll <- polls, into: %{} do
        {poll.id,
         %{total: final["total"], invited: final["invited"], answered: final["answered"]}}
      end

    counts = counts |> Map.merge(open) |> Map.merge(final)

    Map.new(ids, &{&1, Map.get(counts, &1, %{total: 0, invited: 0, answered: 0})})
  end

  @doc """
  The best options so far of each poll (see `best_option_ids/2`), for the
  poll list: `%{poll_id => [option_id]}`. The number of queries does not depend
  on the number of polls. Options whose numbers may not be shown (see
  `counted_option_ids/1`) are left out.
  """
  @spec best_options([Poll.t()]) :: %{Poll.id() => [String.t()]}
  def best_options(polls) do
    ids = Enum.map(polls, & &1.id)
    counted = counted_options(polls)

    counts =
      from(v in Vote,
        where: v.poll_id in ^ids,
        group_by: [v.poll_id, v.option_id, v.answer],
        select: {v.poll_id, v.option_id, v.answer, count(v.id)}
      )
      |> Repo.all()
      |> Enum.concat(Open.vote_counts(ids))
      |> Enum.group_by(&elem(&1, 0), fn {_poll, option, answer, n} -> {option, answer, n} end)

    Map.new(polls, fn
      %Poll{final_counts: %{}} = poll ->
        {poll.id, best_option_ids(poll, final_totals(poll))}

      poll ->
        poll_counts = Map.get(counts, poll.id, [])

        totals =
          for option <- poll.options,
              MapSet.member?(counted[poll.id], to_string(option.id)),
              into: %{} do
            {to_string(option.id),
             Map.new(Vote.answers(), fn answer ->
               {answer,
                Enum.find_value(poll_counts, 0, fn {option_id, a, n} ->
                  if option_id == option.id and a == answer, do: n
                end)}
             end)}
          end

        {poll.id, best_option_ids(poll, totals)}
    end)
  end

  @doc "Counts the polls of a project that are open for answers."
  @spec count_open_polls(Keila.Projects.Project.id()) :: non_neg_integer()
  def count_open_polls(project_id) do
    from(p in Poll, where: p.project_id == ^project_id and p.state == :open)
    |> Repo.aggregate(:count)
  end

  @doc "Returns a poll with its options, or `nil`."
  @spec get_poll(Poll.id()) :: Poll.t() | nil
  def get_poll(id) do
    case Repo.get(Poll, id) do
      nil -> nil
      poll -> Repo.preload(poll, :options)
    end
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc "Returns a poll of the given project with its options, or `nil`."
  @spec get_project_poll(Keila.Projects.Project.id(), Poll.id()) :: Poll.t() | nil
  def get_project_poll(project_id, id) do
    case get_poll(id) do
      %Poll{project_id: ^project_id} = poll -> poll
      _ -> nil
    end
  end

  @doc """
  Creates a draft poll. `params` may contain `"options"`, a list of maps with
  `starts_at`, `ends_at` and `all_day`.
  """
  @spec create_poll(Keila.Projects.Project.id(), map()) ::
          {:ok, Poll.t()} | {:error, Ecto.Changeset.t()}
  def create_poll(project_id, params) do
    params
    |> stringify()
    |> Map.put("project_id", project_id)
    |> Poll.creation_changeset()
    |> Repo.insert()
  end

  @doc """
  Creates a poll and adds the contacts of the given segments as invitees,
  in one transaction (ADR 0011, step 3). Without segments it is the same as
  `create_poll/2`.
  """
  @spec create_poll_with_invitees(Keila.Projects.Project.id(), map(), [String.t()]) ::
          {:ok, Poll.t()} | {:error, Ecto.Changeset.t()}
  def create_poll_with_invitees(project_id, params, segment_ids) do
    segment_ids = Enum.reject(List.wrap(segment_ids), &(&1 in [nil, ""]))

    Repo.transaction(fn ->
      with {:ok, poll} <- create_poll(project_id, params),
           contacts = if(segment_ids == [], do: [], else: preview_invitees(poll, segment_ids)),
           {:ok, _count} <- add_participants(poll, Enum.map(contacts, & &1.id)) do
        poll
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Creates a draft date poll that everybody with the link can answer, with its
  settings, in one transaction (see `Keila.Polls.Open`).
  """
  @spec create_open_poll(Keila.Projects.Project.id(), map(), Open.changes()) ::
          {:ok, Poll.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_open_poll(project_id, params, changes) do
    changeset =
      params |> stringify() |> Map.put("project_id", project_id) |> Poll.creation_changeset()

    draft = %Poll{project_id: project_id, kind: Ecto.Changeset.get_field(changeset, :kind)}

    in_transaction(fn ->
      with {:ok, open} <- Open.choose_audience(draft, nil, :open),
           {changeset, settings} = Open.prepare(changeset, open, changes),
           {:ok, poll} <- Repo.insert(changeset),
           {:ok, _settings} <- Open.save_settings(settings, poll) do
        {:ok, poll}
      end
    end)
  end

  @doc "The helper lists that belong to an event, oldest first."
  @spec helper_lists_of_event(Keila.Events.Event.t()) :: [Poll.t()]
  def helper_lists_of_event(%{id: event_id, project_id: project_id}) do
    from(p in Poll,
      where: p.project_id == ^project_id and p.event_id == ^event_id and p.kind == :helpers,
      order_by: [asc: p.inserted_at, asc: p.id]
    )
    |> Repo.all()
  end

  @doc """
  Settings for a new poll (ADR 0011, step 3): time zone, language, sender,
  template and signature of the project's last poll, or else of its last
  event, and answers until seven days from now.
  """
  @spec new_poll(Keila.Projects.Project.id(), DateTime.t()) :: Poll.t()
  def new_poll(project_id, now \\ DateTime.utc_now()) do
    fields = [:time_zone, :language, :sender_id, :template_id, :signatur]

    last =
      from(p in Poll,
        where: p.project_id == ^project_id,
        order_by: [desc: p.inserted_at],
        limit: 1,
        select: map(p, ^fields)
      )
      |> Repo.one() ||
        from(e in Keila.Events.Event,
          where: e.project_id == ^project_id,
          order_by: [desc: e.inserted_at],
          limit: 1,
          select: map(e, ^fields)
        )
        |> Repo.one() || Keila.ProjectSettings.appointment_defaults(project_id)

    struct(
      %Poll{options: [], closes_at: default_closes_at(now)},
      Map.reject(last, fn {_k, v} -> is_nil(v) end)
    )
  end

  # Answers until seven days from now, on the full hour.
  defp default_closes_at(now) do
    now
    |> DateTime.add(7 * 86_400, :second)
    |> DateTime.truncate(:second)
    |> Map.merge(%{minute: 0, second: 0})
  end

  @copied_fields [
    :kind,
    :max_choices,
    :results_hidden,
    :title,
    :description,
    :location,
    :online_meeting_url,
    :time_zone,
    :language,
    :signatur,
    :anonymous,
    :show_names,
    :reminders_enabled,
    :allow_remarks,
    :allow_maybe,
    :notify_organizers,
    :sender_id,
    :template_id
  ]

  @doc """
  "Use as new poll" (ADR 0011, step 4): creates a draft with the texts,
  settings and invitees of `poll`, and the options of a choice. Dates, answers,
  remarks and the link to an event are not copied; answers are open until
  seven days from now.
  """
  @spec copy_poll(Poll.t(), DateTime.t()) :: {:ok, Poll.t()} | {:error, term()}
  def copy_poll(%Poll{} = poll, now \\ DateTime.utc_now()) do
    params =
      poll
      |> Map.take(@copied_fields)
      |> Map.put(:closes_at, default_closes_at(now))
      |> copy_options(poll)

    contact_ids =
      from(p in Participant,
        where: p.poll_id == ^poll.id and not is_nil(p.contact_id),
        select: p.contact_id
      )
      |> Repo.all()

    Repo.transaction(fn ->
      with {:ok, copy} <- create_poll(poll.project_id, params),
           {:ok, _count} <- add_participants(copy, contact_ids) do
        :ok = Open.copy_settings(poll, copy)
        copy
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp copy_options(params, %Poll{kind: :choice} = poll) do
    options =
      poll
      |> Repo.preload(:options)
      |> Map.fetch!(:options)
      |> Enum.map(&%{"label" => &1.label, "capacity" => if(not poll.anonymous, do: &1.capacity)})

    params |> stringify() |> Map.put("options", options)
  end

  defp copy_options(params, _poll), do: params

  @doc """
  Updates a poll. Options that are left out of `"options"` are removed
  together with their answers. `open` holds what changes for an open date poll,
  or makes a draft one; both are saved together or not at all (see
  `Keila.Polls.Open.prepare/3`).
  """
  @spec update_poll(Poll.t(), map(), Open.changes()) ::
          {:ok, Poll.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_poll(poll, params, open \\ %{})

  def update_poll(%Poll{state: state}, _params, _open) when state in [:closed, :archived],
    do: {:error, :poll_closed}

  def update_poll(%Poll{} = poll, params, changes) do
    params = stringify(params)

    # Locked, so that answers and closing wait until the dates are saved.
    in_transaction(fn ->
      poll = lock_poll!(poll.id)
      open = Open.lock_settings(poll)

      # An open poll ends at its closing time, whether somebody closes it or not.
      if poll.state in [:closed, :archived] or (open && Open.ended?(poll)) do
        {:error, :poll_closed}
      else
        with {:ok, open} <- Open.choose_audience(poll, open, changes[:audience]),
             do: do_update_poll(poll, params, open, changes)
      end
    end)
  end

  defp do_update_poll(poll, params, open, changes) do
    # A limit checked against the sign-ups of an anonymous poll would tell
    # their number by trial and error.
    taken = if poll.anonymous, do: %{}, else: taken_places(poll)

    {changeset, settings} =
      poll
      |> Poll.update_changeset(params, answered_option_ids(poll), taken)
      |> Open.prepare(open, changes)

    changeset = keep_answers_to_choose_from(changeset)

    answered =
      from(p in Participant, where: p.poll_id == ^poll.id and not is_nil(p.answered_at))

    if Ecto.Changeset.get_change(changeset, :show_names) == true and Repo.exists?(answered) do
      {:error, :answers_private}
    else
      if changeset.valid?, do: forget_earlier_answers(changeset)

      with {:ok, poll} <- Repo.update(changeset),
           {:ok, _settings} <- Open.save_settings(settings, poll),
           do: {:ok, poll}
    end
  end

  # Everybody has the same answers to choose from, so "maybe" cannot be switched
  # on or off once somebody has answered.
  defp keep_answers_to_choose_from(%{data: poll} = changeset) do
    if Map.has_key?(changeset.changes, :allow_maybe) and answered?(poll),
      do:
        Ecto.Changeset.add_error(changeset, :allow_maybe, "cannot be changed",
          validation: :answered
        ),
      else: changeset
  end

  @doc """
  Whether somebody has answered the poll. The answers count too: those of an
  anonymous poll stay when the person is removed.
  """
  @spec answered?(Poll.t()) :: boolean()
  def answered?(%Poll{id: poll_id}) do
    Repo.exists?(from(v in Vote, where: v.poll_id == ^poll_id)) or
      Repo.exists?(
        from(p in Participant, where: p.poll_id == ^poll_id and not is_nil(p.answered_at))
      ) or Repo.exists?(from(r in OpenResponse, where: r.poll_id == ^poll_id))
  end

  # Organisers who switch the notice on are told about answers from now on,
  # not about ones left over from an earlier time it was on.
  defp forget_earlier_answers(%{data: poll} = changeset) do
    if Ecto.Changeset.get_change(changeset, :notify_organizers) == true do
      from(p in Participant, where: p.poll_id == ^poll.id and p.notice_pending)
      |> Repo.update_all(set: [notice_pending: false])

      from(m in NoticeMark, where: m.poll_id == ^poll.id) |> Repo.delete_all()
    end
  end

  @doc """
  The ids of the options that have at least one answer. Their time cannot
  be changed any more, because the answers were given for that time.
  """
  @spec answered_option_ids(Poll.t()) :: MapSet.t()
  def answered_option_ids(%Poll{id: poll_id}) do
    open =
      from(v in OpenVote,
        join: o in Option,
        on: o.id == v.option_id,
        where: o.poll_id == ^poll_id,
        select: v.option_id
      )

    from(v in Vote, where: v.poll_id == ^poll_id, select: v.option_id, union: ^open)
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  Opens a poll for answers. It needs at least one option, and an anonymous poll
  no limit. An open date poll must also meet `Keila.Polls.Open.check_opening/1`.
  """
  @spec open_poll(Poll.t()) :: {:ok, Poll.t()} | {:error, atom()}
  def open_poll(%Poll{state: :draft} = poll) do
    with_locked_poll(poll, [:draft], fn current ->
      cond do
        current.options == [] ->
          {:error, :no_options}

        # A draft from an earlier version may still have one
        current.anonymous and Enum.any?(current.options, & &1.capacity) ->
          {:error, :anonymous_limit}

        true ->
          with :ok <- Open.check_opening(current) do
            current |> Poll.state_changeset(%{state: :open, opened_at: now()}) |> Repo.update()
          end
      end
    end)
  end

  def open_poll(%Poll{}), do: {:error, :invalid_state}

  @doc """
  Closes a poll, optionally with the chosen option. After closing, no more
  answers are accepted.
  """
  @spec close_poll(Poll.t(), Option.id() | nil) :: {:ok, Poll.t()} | {:error, atom()}
  def close_poll(poll, chosen_option_id \\ nil)

  def close_poll(%Poll{state: state} = poll, chosen_option_id) when state in [:open, :closed] do
    in_transaction(fn ->
      case lock_poll!(poll.id) do
        %Poll{kind: :date, event_id: event_id} when not is_nil(event_id) ->
          {:error, :event_exists}

        current ->
          with {:ok, poll} <- do_close_poll(current, chosen_option_id) do
            Keila.Polls.OpenMailer.date_chosen(poll)
            {:ok, poll}
          end
      end
    end)
  end

  def close_poll(%Poll{}, _), do: {:error, :invalid_state}

  defp do_close_poll(%Poll{state: state} = poll, chosen_option_id)
       when state in [:open, :closed] do
    chosen =
      if chosen_option_id,
        do: Enum.find(poll.options, &(to_string(&1.id) == to_string(chosen_option_id)))

    if chosen_option_id && is_nil(chosen) do
      {:error, :unknown_option}
    else
      poll
      |> Poll.state_changeset(%{
        state: :closed,
        closed_at: poll.closed_at || now(),
        chosen_option_id: chosen && chosen.id
      })
      |> Repo.update()
    end
  end

  defp do_close_poll(%Poll{}, _), do: {:error, :invalid_state}

  @doc """
  Fixes the date of a poll in one step (ADR 0011): closes the poll with the
  chosen option and, when asked for,

    * `create_event: true` creates the draft event (see `create_event/2`),
    * `inform: true` tells all invitees the date by email, with a calendar
      file (see `Keila.Polls.Mailer.send_date_fixed/1`).

  A different date can be chosen later (ADR 0011, step 4). A draft event
  created from the poll then moves to the new date. Once the invitation of
  that event went out, the date can only be changed on the event, and
  `{:error, :event_invited}` is returned.

  In an open poll, people who asked for the date are always told, see
  `Keila.Polls.OpenMailer`.

  Returns the poll, the new event (or `nil`), whether a draft event was
  moved and the number of emails.

  All steps run in one transaction while the poll is locked: if one fails,
  nothing is changed and no email is queued. The emails are only queued
  here and sent afterwards.
  """
  @spec fix_date(Poll.t(), Option.id(), keyword(), Keila.Events.actor()) ::
          {:ok,
           %{
             poll: Poll.t(),
             event: Keila.Events.Event.t() | nil,
             moved_event: boolean(),
             informed: integer()
           }}
          | {:error, atom() | Ecto.Changeset.t()}
  def fix_date(%Poll{kind: kind}, _option_id, _opts, _actor) when kind != :date,
    do: {:error, :not_a_date_poll}

  def fix_date(%Poll{} = poll, option_id, opts, actor) do
    in_transaction(fn -> poll.id |> lock_poll!() |> do_fix_date(option_id, opts, actor) end)
    |> case do
      {:ok, result} -> {:ok, %{result | poll: get_poll(poll.id)}}
      error -> error
    end
  end

  defp do_fix_date(%Poll{} = poll, option_id, opts, actor) do
    create_event? = Keyword.get(opts, :create_event, false) and is_nil(poll.event_id)
    inform? = Keyword.get(opts, :inform, false)

    cond do
      option_id in [nil, ""] ->
        {:error, :unknown_option}

      inform? and is_nil(poll.sender_id) ->
        {:error, :no_sender}

      changes_date?(poll, option_id) and not is_nil(invited_event(poll)) ->
        {:error, :event_invited}

      true ->
        move? = changes_date?(poll, option_id) and not is_nil(poll.event_id)

        with {:ok, poll} <- do_close_poll(poll, option_id),
             {:ok, moved?} <- if(move?, do: move_event(poll, actor), else: {:ok, false}),
             {:ok, event} <- if(create_event?, do: create_event(poll, actor), else: {:ok, nil}),
             {:ok, informed} <-
               if(inform?,
                 do: Keila.Polls.Mailer.send_date_fixed(get_poll(poll.id)),
                 else: {:ok, 0}
               ) do
          # People who answered an open poll and asked for the date
          informed = informed + Keila.Polls.OpenMailer.date_chosen(poll)
          {:ok, %{poll: poll, event: event, moved_event: moved?, informed: informed}}
        end
    end
  end

  @doc """
  The event created from the poll once its invitation has gone out (or it
  was published), else `nil`. Its date can then only be changed on the event.
  """
  @spec invited_event(Poll.t()) :: Keila.Events.Event.t() | nil
  def invited_event(%Poll{event_id: nil}), do: nil

  def invited_event(%Poll{event_id: event_id}) do
    case Keila.Events.get_event(event_id) do
      %{invitations_sent_at: sent} = event when not is_nil(sent) -> event
      %{state: state} = event when state != :draft -> event
      _ -> nil
    end
  end

  @doc "Whether fixing `option_id` replaces a date that was already chosen."
  @spec changes_date?(Poll.t(), term()) :: boolean()
  def changes_date?(%Poll{chosen_option_id: nil}, _option_id), do: false

  def changes_date?(%Poll{chosen_option_id: chosen}, option_id),
    do: to_string(chosen) != to_string(option_id)

  # Moves the draft event of the poll to the chosen date.
  defp move_event(%Poll{} = poll, actor) do
    poll = get_poll(poll.id)
    option = Enum.find(poll.options, &(&1.id == poll.chosen_option_id))

    case Keila.Events.get_event(poll.event_id) do
      nil ->
        {:ok, false}

      event ->
        params = %{
          "starts_at" => option.starts_at,
          "ends_at" => option.ends_at,
          "all_day" => option.all_day
        }

        case Keila.Events.update_event(event, params, actor) do
          {:ok, _event} -> {:ok, true}
          {:error, reason} -> {:error, reason}
        end
    end
  end

  @doc "Archives a closed poll. Archived polls are kept but hidden from the list."
  @spec archive_poll(Poll.t()) :: {:ok, Poll.t()} | {:error, atom()}
  def archive_poll(%Poll{state: :closed} = poll),
    do: poll |> Poll.state_changeset(%{state: :archived}) |> Repo.update()

  def archive_poll(%Poll{}), do: {:error, :invalid_state}

  @doc """
  Moves a poll to the trash. A running poll has to be closed first.

  The answers of invited people go to the trash with it. The answers to an open
  date poll are deleted at once: these people were told a date for the deletion,
  and an entry in the trash could be kept longer.
  """
  @spec delete_poll(Poll.t()) :: :ok | {:error, atom()}
  def delete_poll(%Poll{} = poll) do
    with_locked_poll(poll, [:draft, :closed, :archived], fn current ->
      with :ok <- delete_open_answers(current) do
        :ok = Keila.Trash.put_poll(current)
        Repo.delete(current)
      end
    end)
    |> case do
      {:ok, _} -> :ok
      error -> error
    end
  end

  defp delete_open_answers(poll) do
    with %{} <- Open.settings(poll),
         {:ok, _count} <- Open.delete_all_responses(poll) do
      :ok
    else
      nil -> :ok
      error -> error
    end
  end

  defp with_locked_poll(poll, states, fun) do
    in_transaction(fn ->
      current = Repo.one(from(p in Poll, where: p.id == ^poll.id, lock: "FOR UPDATE"))

      if current && current.state in states,
        do: fun.(Repo.preload(current, :options)),
        else: {:error, :invalid_state}
    end)
  end

  @doc """
  Creates a draft event from a closed poll with a chosen option: title,
  description, location, time zone, language, sender, template, signature
  and the time of the option, with the same invitees (also those who
  answered no; organisers can remove them before sending). Nothing is sent.
  The poll then links to the event.
  """
  @spec create_event(Poll.t(), Keila.Events.actor()) ::
          {:ok, Keila.Events.Event.t()} | {:error, atom() | Ecto.Changeset.t()}
  def create_event(%Poll{} = poll, actor) do
    in_transaction(fn ->
      poll = lock_poll!(poll.id)
      option = Enum.find(poll.options, &(&1.id == poll.chosen_option_id))

      cond do
        poll.kind != :date -> {:error, :not_a_date_poll}
        poll.state not in [:closed, :archived] or is_nil(option) -> {:error, :no_chosen_option}
        poll.event_id -> {:error, :event_exists}
        true -> do_create_event(poll, option, actor)
      end
    end)
  end

  defp do_create_event(poll, option, actor) do
    Repo.transaction(fn ->
      params = %{
        "title" => poll.title,
        "description" => poll.description,
        "location" => poll.location,
        "online_meeting_url" => poll.online_meeting_url,
        "time_zone" => poll.time_zone,
        "language" => poll.language,
        "sender_id" => poll.sender_id,
        "template_id" => poll.template_id,
        "signatur" => poll.signatur,
        "starts_at" => option.starts_at,
        "ends_at" => option.ends_at,
        "all_day" => option.all_day
      }

      event =
        case Keila.Events.create_event(poll.project_id, params) do
          {:ok, event} -> event
          {:error, changeset} -> Repo.rollback(changeset)
        end

      contact_ids =
        from(p in Participant,
          where: p.poll_id == ^poll.id and not is_nil(p.contact_id),
          select: p.contact_id
        )
        |> Repo.all()

      # Always empty for an open date poll: who answered it does not become a
      # participant of the event.
      if contact_ids != [] do
        case Keila.Events.add_participants(event, contact_ids, actor) do
          {:ok, _} -> :ok
          {:error, reason} -> Repo.rollback(reason)
        end
      end

      poll |> Poll.state_changeset(%{event_id: event.id}) |> Repo.update!()
      event
    end)
  end

  @doc """
  Returns `true` while a poll accepts answers: it is open and its closing
  time (if any) has not passed.
  """
  @spec accepts_answers?(Poll.t(), DateTime.t()) :: boolean()
  def accepts_answers?(%Poll{} = poll, now \\ DateTime.utc_now()) do
    poll.state == :open and
      (is_nil(poll.closes_at) or DateTime.compare(now, poll.closes_at) == :lt)
  end

  # ---------------------------------------------------------------------------
  # Participants
  # ---------------------------------------------------------------------------

  @doc """
  Adds contacts of the poll's project as participants. Contacts that are
  already participants or belong to another project are skipped. Returns
  the number of added participants. An open date poll takes no invited people.
  """
  @spec add_participants(Poll.t(), [Contact.id()]) ::
          {:ok, non_neg_integer()} | {:error, atom()}
  def add_participants(%Poll{state: state}, _contact_ids) when state in [:closed, :archived],
    do: {:error, :poll_closed}

  def add_participants(%Poll{} = poll, contact_ids) do
    contact_ids =
      from(c in Contact,
        where: c.project_id == ^poll.project_id and c.id in ^contact_ids,
        # Eventletter: who only registered for an event is not invited (ADR 0032)
        where: fragment("coalesce(?->>'registration_only', '') <> 'yes'", c.data),
        select: c.id
      )
      |> Repo.all()

    now = now()

    rows =
      Enum.map(contact_ids, fn contact_id ->
        %{
          project_id: poll.project_id,
          poll_id: poll.id,
          contact_id: contact_id,
          link_version: 1,
          inserted_at: now,
          updated_at: now
        }
      end)

    Repo.transaction(fn ->
      # Waits for a poll that is being made open, and the other way round.
      from(p in Poll, where: p.id == ^poll.id, lock: "FOR KEY SHARE", select: p.id) |> Repo.one()
      if Open.settings(poll), do: Repo.rollback(:open_poll)

      rows
      |> Enum.chunk_every(1_000)
      |> Enum.reduce(0, fn batch, total ->
        {count, _} =
          Repo.insert_all(Participant, batch,
            on_conflict: :nothing,
            conflict_target:
              {:unsafe_fragment, "(poll_id, contact_id) WHERE contact_id IS NOT NULL"}
          )

        total + count
      end)
    end)
  end

  @doc """
  Returns the contacts that would be invited for the given segments, without
  contacts that already take part. Unsubscribed and unreachable contacts are
  excluded unless `include_inactive: true` is given (same rules as events).
  """
  @spec preview_invitees(Poll.t(), [String.t()], keyword()) :: [Contact.t()]
  def preview_invitees(%Poll{} = poll, segment_ids, opts \\ []) do
    existing =
      from(p in Participant,
        where: p.poll_id == ^poll.id and not is_nil(p.contact_id),
        select: p.contact_id
      )
      |> Repo.all()

    Keila.Events.select_contacts(poll.project_id, segment_ids, [], existing, opts)
  end

  @doc """
  Removes a participant who has not answered yet. People who answered stay,
  so results do not change silently. The emails to the person no longer tell that
  they were invited, and one that is still waiting is not sent.
  """
  @spec remove_participant(Poll.t(), term()) :: :ok | {:error, :not_found | :answered}
  def remove_participant(%Poll{id: poll_id}, participant_id) do
    Repo.transaction(fn ->
      query =
        from(p in Participant,
          where: p.poll_id == ^poll_id and p.id == ^participant_id,
          lock: "FOR UPDATE"
        )

      case Repo.one(query) do
        nil ->
          Repo.rollback(:not_found)

        %Participant{answered_at: %DateTime{}} ->
          Repo.rollback(:answered)

        participant ->
          erase_emails(participant)
          Repo.delete!(participant)
      end
    end)
    |> case do
      {:ok, _} -> :ok
      error -> error
    end
  rescue
    Ecto.Query.CastError -> {:error, :not_found}
  end

  defp erase_emails(%Participant{id: id}) do
    from(n in Keila.Polls.Notification,
      where: n.participant_id == ^id and not is_nil(n.message_id),
      select: n.message_id
    )
    |> MessageContent.with_ids()
    |> MessageContent.erase()
  end

  @doc "Returns the participants of a poll with their contacts."
  @spec get_poll_participants(Poll.t()) :: [Participant.t()]
  def get_poll_participants(%Poll{id: poll_id}) do
    from(p in Participant,
      where: p.poll_id == ^poll_id,
      preload: :contact,
      order_by: [asc: p.inserted_at, asc: p.id]
    )
    |> Repo.all()
  end

  @doc """
  Marks that emails do not reach a participant (`failed?: true`), or takes
  the mark back. The mark keeps the time and the user who set it. Polls have
  no record in the change history, so taking it back leaves no trace.
  """
  @spec set_delivery_failed(Poll.t(), term(), boolean(), Keila.Events.actor()) ::
          {:ok, Participant.t()} | {:error, :not_found}
  def set_delivery_failed(%Poll{id: poll_id}, participant_id, failed?, actor) do
    case Repo.get_by(Participant, poll_id: poll_id, id: participant_id) do
      nil ->
        {:error, :not_found}

      participant ->
        participant
        |> Ecto.Changeset.change(
          delivery_failed_at: if(failed?, do: now()),
          delivery_failed_by: if(failed?, do: delivery_actor_id(actor))
        )
        |> Repo.update()
    end
  rescue
    Ecto.Query.CastError -> {:error, :not_found}
  end

  defp delivery_actor_id({:user, id}), do: to_string(id)
  defp delivery_actor_id(_actor), do: nil

  @doc "Delivery status per participant id, see `Keila.Delivery`."
  @spec delivery_statuses(Poll.t(), [Participant.t()]) :: %{
          Participant.id() => Keila.Delivery.status()
        }
  def delivery_statuses(%Poll{id: poll_id}, participants),
    do: Keila.Delivery.statuses(Keila.Polls.Notification, :poll_id, poll_id, participants)

  @doc "Returns a participant, or `nil`."
  @spec get_participant(Participant.id()) :: Participant.t() | nil
  def get_participant(id) do
    Repo.get(Participant, id)
  rescue
    Ecto.Query.CastError -> nil
  end

  # ---------------------------------------------------------------------------
  # Personal links
  # ---------------------------------------------------------------------------

  @doc "Returns the HMAC of a participant's personal link."
  @spec answer_link_hmac(Participant.id(), integer()) :: String.t()
  def answer_link_hmac(participant_id, link_version),
    do: PersonalLinks.hmac(@link_purpose, participant_id, link_version)

  @doc "Checks a personal link and returns the participant."
  @spec verify_answer_link(String.t(), String.t(), String.t()) ::
          {:ok, Participant.t()} | :error
  def verify_answer_link(participant_id, link_version, hmac),
    do:
      PersonalLinks.verify(@link_purpose, participant_id, link_version, hmac, &get_participant/1)

  @doc "Returns the personal answer URL of a participant."
  @spec answer_url(Participant.t()) :: String.t()
  def answer_url(%Participant{} = participant) do
    KeilaWeb.Router.Helpers.public_poll_url(
      KeilaWeb.Endpoint,
      :link,
      participant.id,
      participant.link_version,
      answer_link_hmac(participant.id, participant.link_version)
    )
  end

  @doc "Revokes all personal links of a participant issued so far."
  @spec revoke_answer_link(Participant.t()) :: {:ok, Participant.t()}
  def revoke_answer_link(%Participant{} = participant) do
    participant
    |> Ecto.Changeset.change(link_version: participant.link_version + 1)
    |> Repo.update()
  end

  # ---------------------------------------------------------------------------
  # Answers
  # ---------------------------------------------------------------------------

  @doc """
  Saves the answers of a participant. `answers` maps option ids to `"yes"`,
  `"maybe"`, `"no"` or `""` (not answered). Options that are not in the map
  keep their answer. Unknown options and values are rejected.
  """
  @spec answer(Participant.t(), map()) :: {:ok, Participant.t()} | {:error, atom()}
  def answer(%Participant{} = participant, answers) when is_map(answers) do
    in_transaction(fn ->
      case lock_for_answers(participant.poll_id) do
        %Poll{} = poll -> save_answers(poll, participant, answers, %{entered_by_organiser: false})
        nil -> {:error, :invalid_answer}
      end
    end)
  end

  def answer(_participant, _answers), do: {:error, :invalid_answer}

  @doc """
  Saves the answers from the answer page (ADR 0011): every date without a
  choice is saved as `no`, so the totals have no gaps. Options:

    * `:remark` - the person's remark; only kept when the poll allows
      remarks and is not anonymous. Left unchanged when not given.
    * `:shown` - the dates the form showed, as `[option_id, fingerprint]`
      pairs (see `option_fingerprint/1`). Only these dates are filled with
      `no`; a date added later stays unanswered. If a shown date was deleted
      or its time changed, nothing is saved and `{:error, :options_changed}`
      is returned.
  """
  @spec answer_all(Participant.t(), map(), keyword()) ::
          {:ok, Participant.t()} | {:error, atom()}
  def answer_all(participant, answers, opts \\ [])

  def answer_all(%Participant{} = participant, answers, opts) when is_map(answers) do
    in_transaction(fn ->
      case lock_for_answers(participant.poll_id) do
        %Poll{} = poll ->
          changes = put_remark(%{entered_by_organiser: false}, poll, opts)

          case shown_options(poll, answers, Keyword.get(opts, :shown)) do
            {:ok, options} ->
              save_answers(poll, participant, fill_with_no(answers, options), changes)

            error ->
              error
          end

        nil ->
          {:error, :invalid_answer}
      end
    end)
  end

  def answer_all(_participant, _answers, _opts), do: {:error, :invalid_answer}

  @doc """
  Saves answers that an organiser enters for an invited person, for example
  after a phone call (ADR 0011). Dates without a choice are saved as `no`,
  the answers are marked as entered by an organiser and the person gets no
  email. Not available in anonymous polls. Takes the `:remark` option of
  `answer_all/3`.
  """
  @spec enter_answers(Poll.t(), Participant.t(), map(), keyword()) ::
          {:ok, Participant.t()} | {:error, atom()}
  def enter_answers(poll, participant, answers, opts \\ [])

  def enter_answers(%Poll{anonymous: true}, _participant, _answers, _opts),
    do: {:error, :anonymous}

  def enter_answers(%Poll{} = poll, %Participant{} = participant, answers, opts)
      when is_map(answers) do
    if participant.poll_id == poll.id do
      in_transaction(fn ->
        poll = lock_for_answers(poll.id)
        current = shown_options(poll)

        if Keyword.get(opts, :shown, current) == current do
          changes = put_remark(%{entered_by_organiser: true}, poll, opts)
          save_answers(poll, participant, fill_with_no(answers, poll.options), changes)
        else
          {:error, :options_changed}
        end
      end)
    else
      {:error, :not_found}
    end
  end

  def enter_answers(_poll, _participant, _answers, _opts), do: {:error, :invalid_answer}

  @remark_length 200

  @doc "Maximum length of a remark."
  def remark_length, do: @remark_length

  @doc "Whether people can add a remark to their answers in this poll."
  @spec remarks?(Poll.t()) :: boolean()
  def remarks?(%Poll{allow_remarks: true, anonymous: false}), do: true
  def remarks?(%Poll{}), do: false

  defp put_remark(changes, poll, opts) do
    case Keyword.fetch(opts, :remark) do
      {:ok, remark} when is_binary(remark) or is_nil(remark) ->
        if remarks?(poll), do: Map.put(changes, :remark, clean_remark(remark)), else: changes

      _other ->
        changes
    end
  end

  defp clean_remark(nil), do: nil

  defp clean_remark(remark) do
    case remark |> String.trim() |> String.slice(0, @remark_length) do
      "" -> nil
      remark -> remark
    end
  end

  @doc """
  A short fingerprint of the date and time of an option. Forms carry it, so
  answers are not saved for a date whose time changed after the form was
  shown.
  """
  @spec option_fingerprint(Option.t()) :: String.t()
  def option_fingerprint(option) do
    data = "#{option.starts_at}|#{option.ends_at}|#{option.all_day}|#{option.label}"
    :crypto.hash(:sha256, data) |> Base.url_encode64(padding: false) |> binary_part(0, 16)
  end

  @doc "The `[option_id, fingerprint]` pairs of all options of a poll."
  @spec shown_options(Poll.t()) :: [[String.t()]]
  def shown_options(%Poll{options: options} = poll),
    do: Enum.map(options, &[to_string(&1.id), form_fingerprint(&1, poll)])

  defp form_fingerprint(option, %Poll{show_names: true}),
    do: "shared:" <> option_fingerprint(option)

  defp form_fingerprint(option, _poll), do: option_fingerprint(option)

  defp shown_options(poll, _answers, nil), do: {:ok, poll.options}

  defp shown_options(poll, answers, shown) when is_list(shown) do
    current = Map.new(poll.options, &{to_string(&1.id), &1})

    options =
      Enum.map(shown, fn
        [id, fingerprint] when is_binary(id) ->
          with %Option{} = option <- Map.get(current, id),
               true <- form_fingerprint(option, poll) == fingerprint do
            option
          end

        _other ->
          nil
      end)

    shown_ids = MapSet.new(for [id | _] <- shown, do: to_string(id))

    cond do
      poll.kind == :choice and not is_nil(poll.max_choices) and
          MapSet.size(shown_ids) != map_size(current) ->
        {:error, :options_changed}

      Enum.any?(options, &(not match?(%Option{}, &1))) ->
        {:error, :options_changed}

      Enum.any?(Map.keys(answers), &(not MapSet.member?(shown_ids, to_string(&1)))) ->
        {:error, :options_changed}

      true ->
        {:ok, options}
    end
  end

  defp shown_options(_poll, _answers, _shown), do: {:error, :options_changed}

  defp fill_with_no(answers, options) do
    Enum.reduce(options, answers, fn option, acc ->
      id = to_string(option.id)

      case Map.get(acc, id) do
        value when value in [nil, ""] -> Map.put(acc, id, "no")
        _value -> acc
      end
    end)
  end

  # Runs while the poll is locked for sharing (see `share_lock_poll/1`): the
  # poll cannot be closed or its dates changed until the answers are saved.
  defp save_answers(poll, participant, answers, changes) do
    option_ids = MapSet.new(poll.options, &to_string(&1.id))

    with :ok <- check_can_answer(poll, participant),
         {:ok, answers} <- parse_answers(answers, option_ids),
         :ok <- check_choices(poll, participant, answers),
         :ok <- check_places(poll, participant, answers) do
      Repo.transaction(fn ->
        owner = vote_owner(poll, participant)
        now = now()
        # An anonymous vote says nothing about when it was cast
        cast_at = if poll.anonymous, do: poll.inserted_at, else: now
        log = log_opts(poll)

        for {option_id, answer} <- answers do
          owner |> vote_query(option_id) |> Repo.delete_all(log)

          if answer do
            Repo.insert!(
              struct(
                Vote,
                Map.merge(owner, %{
                  poll_id: poll.id,
                  option_id: option_id,
                  answer: answer,
                  inserted_at: cast_at,
                  updated_at: cast_at
                })
              ),
              log
            )
          end
        end

        if poll.anonymous, do: mix_ballots(poll)

        participant
        |> Ecto.Changeset.change(Map.put(changes, :answered_at, now))
        |> mark_for_organizers(poll, changes)
        |> Repo.update!()
      end)
    end
  end

  # Answers that organisers enter themselves are no news to them. An anonymous
  # poll is marked as a whole (see `Keila.Polls.NoticeMark`). The change of the
  # participant is forced because it may have been read before the last notice.
  # The poll row is not written here: answers may hold only a shared lock on it,
  # and two of them writing the row would deadlock.
  defp mark_for_organizers(changeset, %Poll{notify_organizers: true} = poll, %{
         entered_by_organiser: false
       }) do
    if poll.anonymous do
      Repo.insert_all(NoticeMark, [%{poll_id: poll.id}], on_conflict: :nothing)
      changeset
    else
      Ecto.Changeset.force_change(changeset, :notice_pending, true)
    end
  end

  defp mark_for_organizers(changeset, _poll, _changes), do: changeset

  # Choice limits can change while an answer waits for the poll lock.
  # Decide from the immutable kind, not from an earlier capacity snapshot.
  # Anonymous answers write all votes of the poll anew (`mix_ballots/1`), so
  # they come one after the other, too. Anonymity is fixed once a poll is open.
  defp lock_for_answers(poll_id) do
    from(p in Poll, where: p.id == ^poll_id, select: {p.kind, p.anonymous})
    |> Repo.one()
    |> case do
      {kind, _anonymous?} when kind in [:choice, :helpers] -> lock_poll!(poll_id)
      {_kind, true} -> lock_ballots(poll_id)
      _ -> share_lock_poll(poll_id)
    end
  end

  # Deletes all votes of an anonymous poll and writes them again in random
  # order. Without this, the numbers of the rows, their place in the table and
  # the transaction that wrote them (`xmin`) would say whose vote a row is.
  defp mix_ballots(%Poll{id: poll_id}) do
    {_count, votes} =
      from(v in Vote, where: v.poll_id == ^poll_id, select: map(v, ^@ballot_fields))
      |> Repo.delete_all(log: false)

    votes
    |> Enum.sort_by(fn _vote -> :crypto.strong_rand_bytes(16) end)
    |> Enum.chunk_every(1_000)
    |> Enum.each(&Repo.insert_all(Vote, &1, log: false))
  end

  # A logged ballot key next to the participant of the same request would undo
  # the anonymity (`LOG_LEVEL=debug`).
  defp log_opts(%Poll{anonymous: true}), do: [log: false]
  defp log_opts(%Poll{}), do: []

  # A vote takes one option, a choice at most `max_choices`.
  defp check_choices(%Poll{kind: kind} = poll, _participant, answers)
       when kind in [:vote, :choice] do
    chosen = Enum.count(answers, fn {_id, answer} -> answer == :yes end)
    limit = if kind == :vote, do: 1, else: poll.max_choices

    cond do
      Enum.any?(answers, fn {_id, answer} -> answer == :maybe end) -> {:error, :invalid_answer}
      chosen == 0 -> {:error, :nothing_chosen}
      limit && chosen > limit -> {:error, :too_many_choices}
      true -> :ok
    end
  end

  defp check_choices(%Poll{kind: :helpers}, _participant, answers) do
    if Enum.any?(answers, fn {_id, answer} -> answer == :maybe end),
      do: {:error, :invalid_answer},
      else: :ok
  end

  # The page may have been open since before "maybe" was switched off.
  defp check_choices(%Poll{kind: :date, allow_maybe: false}, _participant, answers) do
    if Enum.any?(answers, fn {_id, answer} -> answer == :maybe end),
      do: {:error, :maybe_not_offered},
      else: :ok
  end

  defp check_choices(_poll, _participant, _answers), do: :ok

  # Whoever has a place keeps it; a full option takes nobody new.
  defp check_places(poll, participant, answers) do
    wanted = for {id, :yes} <- answers, do: id
    limited? = Enum.any?(poll.options, &(&1.capacity && to_string(&1.id) in wanted))
    taken = if limited?, do: taken_places(poll, participant), else: %{}

    full? =
      Enum.any?(poll.options, fn option ->
        id = to_string(option.id)
        option.capacity && id in wanted && Map.get(taken, id, 0) >= option.capacity
      end)

    if full?, do: {:error, :option_full}, else: :ok
  end

  # A deleted contact keeps no place. Anonymous answers name nobody and count.
  defp votes_of_people(%Poll{id: id}) do
    from(v in Vote,
      left_join: p in Participant,
      on: p.id == v.participant_id,
      where: v.poll_id == ^id and (is_nil(v.participant_id) or not is_nil(p.contact_id))
    )
  end

  @doc """
  How many others have said yes to each option, without the answers of
  `participant`.
  """
  @spec taken_places(Poll.t(), Participant.t() | nil) :: %{String.t() => non_neg_integer()}
  def taken_places(%Poll{} = poll, participant \\ nil) do
    query = from(v in votes_of_people(poll), where: v.answer == :yes)

    query =
      case participant && vote_owner(poll, participant) do
        nil ->
          query

        %{participant_id: nil, ballot_key: key} ->
          where(query, [v], is_nil(v.ballot_key) or v.ballot_key != ^key)

        %{participant_id: id} ->
          where(query, [v], is_nil(v.participant_id) or v.participant_id != ^id)
      end

    query
    |> group_by([v], v.option_id)
    |> select([v], {v.option_id, count(v.id)})
    |> Repo.all(log_opts(poll))
    |> Map.new(fn {id, count} -> {to_string(id), count} end)
  end

  defp check_can_answer(poll, participant) do
    cond do
      is_nil(participant.contact_id) -> {:error, :removed}
      not lock_active_participant(poll, participant) -> {:error, :removed}
      not accepts_answers?(poll) -> {:error, :poll_closed}
      true -> :ok
    end
  end

  defp lock_active_participant(poll, participant) do
    from(p in Participant,
      where: p.poll_id == ^poll.id and p.id == ^participant.id,
      where:
        p.contact_id == ^participant.contact_id and p.link_version == ^participant.link_version,
      lock: "FOR UPDATE",
      select: p.id
    )
    |> Repo.one()
    |> then(&(not is_nil(&1)))
  end

  defp parse_answers(answers, option_ids) do
    Enum.reduce_while(answers, {:ok, []}, fn {option_id, value}, {:ok, acc} ->
      with true <- MapSet.member?(option_ids, to_string(option_id)),
           {:ok, answer} <- parse_answer(value) do
        {:cont, {:ok, [{to_string(option_id), answer} | acc]}}
      else
        _ -> {:halt, {:error, :invalid_answer}}
      end
    end)
  end

  defp parse_answer(value) when value in ["", nil], do: {:ok, nil}
  defp parse_answer(value) when value in [:yes, :maybe, :no], do: {:ok, value}
  defp parse_answer("yes"), do: {:ok, :yes}
  defp parse_answer("maybe"), do: {:ok, :maybe}
  defp parse_answer("no"), do: {:ok, :no}
  defp parse_answer(_), do: :error

  defp vote_owner(%Poll{anonymous: true}, participant),
    do: %{participant_id: nil, ballot_key: ballot_key(participant)}

  defp vote_owner(%Poll{}, participant), do: %{participant_id: participant.id, ballot_key: nil}

  defp ballot_key(%Participant{id: id}), do: PersonalLinks.hmac(@ballot_purpose, id, 0)

  defp vote_query(%{participant_id: nil, ballot_key: key}, option_id),
    do: from(v in Vote, where: v.option_id == ^option_id and v.ballot_key == ^key)

  defp vote_query(%{participant_id: id}, option_id),
    do: from(v in Vote, where: v.option_id == ^option_id and v.participant_id == ^id)

  @doc "Returns the answers of a participant as a map of option id to answer."
  @spec answers_of(Participant.t()) :: %{String.t() => atom()}
  def answers_of(%Participant{} = participant) do
    poll = Repo.get!(Poll, participant.poll_id)

    case vote_owner(poll, participant) do
      %{participant_id: nil, ballot_key: key} -> from(v in Vote, where: v.ballot_key == ^key)
      %{participant_id: id} -> from(v in Vote, where: v.participant_id == ^id)
    end
    |> where([v], v.poll_id == ^poll.id)
    |> select([v], {v.option_id, v.answer})
    |> Repo.all(log_opts(poll))
    |> Map.new(fn {option_id, answer} -> {to_string(option_id), answer} end)
  end

  # ---------------------------------------------------------------------------
  # Results
  # ---------------------------------------------------------------------------

  @doc "How many people must have answered an anonymous poll before it is counted."
  @spec min_anonymous_answers() :: pos_integer()
  def min_anonymous_answers, do: @min_anonymous_answers

  @doc """
  The ids of the options whose numbers may be shown, to anybody and in any
  export. In a poll with names these are all options, in an open date poll only
  until its answers are deleted.

  In an anonymous poll only once it is closed, and only options that at least
  `min_anonymous_answers/0` people have answered: counts that move while a poll
  runs, next to the list of who has answered, tell what a person answered, and
  so does the count of a date that was added late and that one person answered.
  In a vote or a choice the counts add up to the number of people, so one
  option below the minimum keeps all of them hidden. A closed poll cannot be
  opened again, so the counts do not change any more.
  """
  @spec counted_option_ids(Poll.t()) :: MapSet.t(String.t())
  def counted_option_ids(%Poll{} = poll) do
    poll = Repo.preload(poll, :options)
    [poll] |> counted_options() |> Map.fetch!(poll.id)
  end

  @doc "Whether the numbers of any option may be shown (see `counted_option_ids/1`)."
  @spec counts_shown?(Poll.t()) :: boolean()
  def counts_shown?(%Poll{anonymous: false} = poll),
    do: Map.get(Open.answers_kept([poll]), poll.id, true)

  def counts_shown?(%Poll{} = poll), do: MapSet.size(counted_option_ids(poll)) > 0

  # The numbers that were kept when the answers were deleted. They hold only what
  # could be shown before.
  defp final_totals(%Poll{final_counts: %{"options" => options}}) do
    Map.new(options, fn {option_id, counts} ->
      {option_id, Map.new(Vote.answers(), &{&1, Map.get(counts, to_string(&1), 0)})}
    end)
  end

  # `%{poll_id => ids of the counted options}`; `polls` need their options.
  defp counted_options(polls) do
    closed = for poll <- polls, poll.anonymous, poll.state in [:closed, :archived], do: poll.id

    enough =
      from(v in Vote,
        where: v.poll_id in ^closed,
        group_by: [v.poll_id, v.option_id],
        having: count(v.ballot_key, :distinct) >= ^@min_anonymous_answers,
        select: {v.poll_id, v.option_id}
      )
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &to_string(elem(&1, 1)))

    answers_kept = Open.answers_kept(polls)

    Map.new(polls, fn poll ->
      all = MapSet.new(poll.options, &to_string(&1.id))
      answered = MapSet.new(Map.get(enough, poll.id, []))

      cond do
        poll.final_counts -> {poll.id, poll |> final_totals() |> Map.keys() |> MapSet.new()}
        answers_kept[poll.id] == false -> {poll.id, MapSet.new()}
        not poll.anonymous -> {poll.id, all}
        poll.kind == :date -> {poll.id, MapSet.intersection(all, answered)}
        MapSet.subset?(all, answered) -> {poll.id, all}
        true -> {poll.id, MapSet.new()}
      end
    end)
  end

  @doc """
  Counts the answers per option: a map of option id to
  `%{yes: n, maybe: n, no: n}`. Options whose numbers may not be shown (see
  `counted_option_ids/1`) have no entry.
  """
  @spec totals(Poll.t()) :: %{String.t() => %{atom() => non_neg_integer()}}
  def totals(%Poll{final_counts: %{}} = poll), do: final_totals(poll)

  def totals(%Poll{} = poll) do
    poll = Repo.preload(poll, :options)
    counted = counted_option_ids(poll)

    counts =
      from(v in votes_of_people(poll),
        group_by: [v.option_id, v.answer],
        select: {v.option_id, v.answer, count(v.id)}
      )
      |> Repo.all()

    open =
      for {_poll, option_id, answer, n} <- Open.vote_counts([poll.id]), do: {option_id, answer, n}

    counts = counts ++ open

    for option <- poll.options,
        MapSet.member?(counted, to_string(option.id)),
        into: %{} do
      {to_string(option.id),
       Map.new(Vote.answers(), fn answer ->
         {answer,
          Enum.find_value(counts, 0, fn {option_id, a, n} ->
            if option_id == option.id and a == answer, do: n
          end)}
       end)}
    end
  end

  @doc """
  The best options of a poll as they may be named to people. Empty when only
  one of several options has numbers (see `counted_option_ids/1`): then there
  is nothing to compare it with.
  """
  @spec best_option_ids(Poll.t(), %{String.t() => map()}) :: [String.t()]
  def best_option_ids(%Poll{options: [_, _ | _]}, totals) when map_size(totals) < 2, do: []
  def best_option_ids(%Poll{}, totals), do: best_option_ids(totals)

  @doc """
  Returns the ids of the best options: most `yes`, then most `yes` plus
  `maybe`. Empty while nobody answered yes or maybe.
  """
  @spec best_option_ids(%{String.t() => map()}) :: [String.t()]
  def best_option_ids(totals) do
    scored = Enum.map(totals, fn {id, t} -> {id, {t.yes, t.yes + t.maybe}} end)

    case Enum.max_by(scored, &elem(&1, 1), fn -> nil end) do
      nil -> []
      {_id, {0, 0}} -> []
      {_id, best} -> for {id, score} <- scored, score == best, do: id
    end
  end

  @doc """
  Returns the answers per person for organisers (and for participants when
  the poll shows names): a list of `{participant, %{option_id => answer}}`
  for everyone who answered. Always empty for anonymous polls.
  """
  @spec answers_by_person(Poll.t()) :: [{Participant.t(), %{String.t() => atom()}}]
  def answers_by_person(%Poll{anonymous: true}), do: []

  def answers_by_person(%Poll{} = poll) do
    votes =
      from(v in Vote,
        where: v.poll_id == ^poll.id and not is_nil(v.participant_id),
        select: {v.participant_id, v.option_id, v.answer}
      )
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), fn {_, option_id, answer} ->
        {to_string(option_id), answer}
      end)

    poll
    |> get_poll_participants()
    |> Enum.filter(&(&1.answered_at && &1.contact))
    |> Enum.map(&{&1, Map.new(Map.get(votes, &1.id, []))})
  end

  @doc """
  The results as CSV for project admins: one row per invited contact with
  email, name, invitation and answer time, whether an organiser entered the
  answers, the remark and the answer per date
  (`yes`, `maybe`, `no` or empty), then one row each with the totals (none for
  `maybe` when the poll does not offer it). In an
  anonymous poll, the rows of people stay without answers, and the totals of an
  option stay empty while they may not be shown (see `counted_option_ids/1`).
  Of an open date poll only the totals are listed, not the people who answered.
  """
  @spec results_csv(Poll.t()) :: String.t()
  def results_csv(%Poll{} = poll), do: poll |> results_table() |> Keila.Events.to_csv()

  @doc "The dates of a poll as the headers of its tables, in the order of the options."
  @spec option_labels(Poll.t()) :: [String.t()]
  def option_labels(%Poll{} = poll) do
    poll = Repo.preload(poll, :options)
    Enum.map(poll.options, &header_label(&1, poll))
  end

  defp header_label(option, %Poll{kind: :date} = poll), do: option_label(option, poll.time_zone)

  defp header_label(option, %Poll{kind: :helpers} = poll),
    do: "#{option.label} #{option_label(option, poll.time_zone)}"

  defp header_label(option, poll), do: Keila.Polls.OptionText.text(option, poll)

  @doc """
  The results with people as rows, the header first. The table of an open date
  poll begins with the date by which the file has to be deleted.
  """
  @spec results_table(Poll.t()) :: [[term()]]
  def results_table(%Poll{} = poll) do
    poll = Repo.preload(poll, :options)

    if settings = Open.settings(poll),
      do: Keila.Polls.OpenTable.rows(poll, settings),
      else: invited_results_table(poll)
  end

  defp invited_results_table(poll) do
    option_ids = Enum.map(poll.options, &to_string(&1.id))
    answers = Map.new(answers_by_person(poll), fn {p, a} -> {p.id, a} end)
    totals = totals(poll)

    header =
      [
        "email",
        "first_name",
        "last_name",
        "invited_at",
        "answered_at",
        "entered_by_organiser",
        "remark"
      ] ++
        option_labels(poll)

    people =
      poll
      |> get_poll_participants()
      |> Enum.filter(& &1.contact)
      |> Enum.map(fn p ->
        person = Map.get(answers, p.id, %{})

        [
          p.contact.email,
          p.contact.first_name,
          p.contact.last_name,
          p.invited_at && DateTime.to_iso8601(p.invited_at),
          p.answered_at && DateTime.to_iso8601(p.answered_at),
          p.answered_at && to_string(p.entered_by_organiser),
          p.remark
        ] ++ Enum.map(option_ids, &Map.get(person, &1))
      end)

    total_rows =
      for answer <- Poll.answers(poll) do
        ["total_#{answer}", nil, nil, nil, nil, nil, nil] ++
          Enum.map(option_ids, &get_in(totals, [&1, answer]))
      end

    [header | people] ++ total_rows
  end

  # Local date (and time) of an option, sortable, for CSV headers.
  defp option_label(option, tz) do
    starts = DateTime.shift_zone!(option.starts_at, tz)

    cond do
      option.all_day ->
        Calendar.strftime(starts, "%Y-%m-%d")

      option.ends_at ->
        Calendar.strftime(starts, "%Y-%m-%d %H:%M") <>
          "-" <> Calendar.strftime(DateTime.shift_zone!(option.ends_at, tz), "%H:%M")

      true ->
        Calendar.strftime(starts, "%Y-%m-%d %H:%M")
    end
  end

  # ---------------------------------------------------------------------------

  defp stringify(params), do: Map.new(params, fn {k, v} -> {to_string(k), v} end)

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)

  # Locks the poll row until the end of the transaction. Closing, fixing the
  # date, creating the event and changing the dates take this lock, so they
  # run one after the other.
  defp lock_poll!(poll_id) do
    from(p in Poll, where: p.id == ^poll_id, lock: "FOR UPDATE")
    |> Repo.one!()
    |> Repo.preload(:options)
  end

  # One anonymous answer at a time. Unlike `lock_poll!/1` it lets rows that
  # belong to the poll, such as email notifications, be added meanwhile.
  defp lock_ballots(poll_id) do
    from(p in Poll, where: p.id == ^poll_id, lock: "FOR NO KEY UPDATE")
    |> Repo.one()
    |> Repo.preload(:options)
  end

  # Answers take a shared lock: several people can answer at the same time,
  # but not while the poll is being closed or changed.
  defp share_lock_poll(poll_id) do
    from(p in Poll, where: p.id == ^poll_id, lock: "FOR SHARE")
    |> Repo.one()
    |> Repo.preload(:options)
  end

  defp in_transaction(fun) do
    Repo.transaction(fn ->
      case fun.() do
        {:ok, value} -> value
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end
end
