defmodule Keila.Polls do
  @moduledoc """
  Date polls (ADR 0007).

  Organisers propose up to 20 dates. Invited contacts answer each one with
  `yes`, `maybe` or `no` through a personal, signed link (see
  `Keila.PersonalLinks`). Answers can be changed until the poll closes.

  ## Anonymous polls

  In an anonymous poll, `poll_participants.answered_at` records that a person
  answered, but the votes carry no participant id. They carry a `ballot_key`
  instead: an HMAC of the participant id with a key derived from
  `SECRET_KEY_BASE`. The person can change their own answers through their
  link, while the database alone does not tell who answered what.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Contacts.Contact
  alias Keila.PersonalLinks
  alias Keila.Polls.{Option, Participant, Poll, Vote}

  @link_purpose "poll-answer"
  @ballot_purpose "poll-ballot"

  # ---------------------------------------------------------------------------
  # Polls
  # ---------------------------------------------------------------------------

  @doc """
  True if date polls are switched on for this instance (`POLLS_ENABLED`).
  While they are off, the menu entry is hidden and all poll pages answer
  with "not found".
  """
  @spec enabled?() :: boolean()
  def enabled?, do: Application.get_env(:keila, :polls_enabled, false) == true

  @doc """
  Lists the polls of a project, newest first. Archived polls are left out
  unless `archived: true` is given; then only archived polls are returned.
  """
  @spec list_project_polls(Keila.Projects.Project.id(), keyword()) :: [Poll.t()]
  def list_project_polls(project_id, opts \\ []) do
    query =
      from(p in Poll,
        where: p.project_id == ^project_id,
        order_by: [desc: p.inserted_at],
        preload: :options
      )

    if Keyword.get(opts, :archived, false),
      do: query |> where([p], p.state == :archived) |> Repo.all(),
      else: query |> where([p], p.state != :archived) |> Repo.all()
  end

  @doc "Number of participants and of those who answered, per poll id."
  @spec participant_counts([Poll.t()]) :: %{
          Poll.id() => %{total: non_neg_integer(), answered: non_neg_integer()}
        }
  def participant_counts(polls) do
    ids = Enum.map(polls, & &1.id)

    counts =
      from(p in Participant,
        where: p.poll_id in ^ids and not is_nil(p.contact_id),
        group_by: p.poll_id,
        select: {p.poll_id, count(p.id), count(p.answered_at)}
      )
      |> Repo.all()
      |> Map.new(fn {id, total, answered} -> {id, %{total: total, answered: answered}} end)

    Map.new(ids, &{&1, Map.get(counts, &1, %{total: 0, answered: 0})})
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
  Updates a poll. Options that are left out of `"options"` are removed
  together with their answers.
  """
  @spec update_poll(Poll.t(), map()) :: {:ok, Poll.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_poll(%Poll{state: state}, _params) when state in [:closed, :archived],
    do: {:error, :poll_closed}

  def update_poll(%Poll{} = poll, params) do
    poll
    |> Repo.preload(:options)
    |> Poll.update_changeset(stringify(params))
    |> Repo.update()
  end

  @doc "Opens a poll for answers. It needs at least one option."
  @spec open_poll(Poll.t()) :: {:ok, Poll.t()} | {:error, atom()}
  def open_poll(%Poll{state: :draft} = poll) do
    poll = Repo.preload(poll, :options)

    if poll.options == [] do
      {:error, :no_options}
    else
      poll |> Poll.state_changeset(%{state: :open, opened_at: now()}) |> Repo.update()
    end
  end

  def open_poll(%Poll{}), do: {:error, :invalid_state}

  @doc """
  Closes a poll, optionally with the chosen option. After closing, no more
  answers are accepted.
  """
  @spec close_poll(Poll.t(), Option.id() | nil) :: {:ok, Poll.t()} | {:error, atom()}
  def close_poll(poll, chosen_option_id \\ nil)

  def close_poll(%Poll{state: state} = poll, chosen_option_id) when state in [:open, :closed] do
    poll = Repo.preload(poll, :options)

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

  def close_poll(%Poll{}, _), do: {:error, :invalid_state}

  @doc "Archives a closed poll. Archived polls are kept but hidden from the list."
  @spec archive_poll(Poll.t()) :: {:ok, Poll.t()} | {:error, atom()}
  def archive_poll(%Poll{state: :closed} = poll),
    do: poll |> Poll.state_changeset(%{state: :archived}) |> Repo.update()

  def archive_poll(%Poll{}), do: {:error, :invalid_state}

  @doc "Deletes a draft poll."
  @spec delete_poll(Poll.t()) :: :ok | {:error, :invalid_state}
  def delete_poll(%Poll{state: :draft} = poll) do
    Repo.delete!(poll)
    :ok
  end

  def delete_poll(%Poll{}), do: {:error, :invalid_state}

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
    poll = Repo.preload(poll, :options, force: true)
    option = Enum.find(poll.options, &(&1.id == poll.chosen_option_id))

    cond do
      poll.state not in [:closed, :archived] or is_nil(option) -> {:error, :no_chosen_option}
      poll.event_id -> {:error, :event_exists}
      true -> do_create_event(poll, option, actor)
    end
  end

  defp do_create_event(poll, option, actor) do
    Repo.transaction(fn ->
      params = %{
        "title" => poll.title,
        "description" => poll.description,
        "location" => poll.location,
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
  the number of added participants.
  """
  @spec add_participants(Poll.t(), [Contact.id()]) ::
          {:ok, non_neg_integer()} | {:error, atom()}
  def add_participants(%Poll{state: state}, _contact_ids) when state in [:closed, :archived],
    do: {:error, :poll_closed}

  def add_participants(%Poll{} = poll, contact_ids) do
    contact_ids =
      from(c in Contact,
        where: c.project_id == ^poll.project_id and c.id in ^contact_ids,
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

    {count, _} =
      Repo.insert_all(Participant, rows,
        on_conflict: :nothing,
        conflict_target: {:unsafe_fragment, "(poll_id, contact_id) WHERE contact_id IS NOT NULL"}
      )

    {:ok, count}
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
  so results do not change silently.
  """
  @spec remove_participant(Poll.t(), term()) :: :ok | {:error, :not_found | :answered}
  def remove_participant(%Poll{id: poll_id}, participant_id) do
    case Repo.get_by(Participant, poll_id: poll_id, id: participant_id) do
      nil -> {:error, :not_found}
      %Participant{answered_at: %DateTime{}} -> {:error, :answered}
      participant -> with {:ok, _} <- Repo.delete(participant), do: :ok
    end
  rescue
    Ecto.Query.CastError -> {:error, :not_found}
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
    poll = get_poll(participant.poll_id)
    option_ids = MapSet.new(poll.options, &to_string(&1.id))

    with :ok <- check_can_answer(poll, participant),
         {:ok, answers} <- parse_answers(answers, option_ids) do
      Repo.transaction(fn ->
        owner = vote_owner(poll, participant)
        now = now()

        for {option_id, answer} <- answers do
          owner |> vote_query(option_id) |> Repo.delete_all()

          if answer do
            Repo.insert!(
              struct(
                Vote,
                Map.merge(owner, %{
                  poll_id: poll.id,
                  option_id: option_id,
                  answer: answer,
                  inserted_at: now,
                  updated_at: now
                })
              )
            )
          end
        end

        participant
        |> Ecto.Changeset.change(answered_at: now)
        |> Repo.update!()
      end)
    end
  end

  def answer(_participant, _answers), do: {:error, :invalid_answer}

  defp check_can_answer(poll, participant) do
    cond do
      is_nil(participant.contact_id) -> {:error, :removed}
      not accepts_answers?(poll) -> {:error, :poll_closed}
      true -> :ok
    end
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
    |> Repo.all()
    |> Map.new(fn {option_id, answer} -> {to_string(option_id), answer} end)
  end

  # ---------------------------------------------------------------------------
  # Results
  # ---------------------------------------------------------------------------

  @doc """
  Counts the answers per option: a map of option id to
  `%{yes: n, maybe: n, no: n}`.
  """
  @spec totals(Poll.t()) :: %{String.t() => %{atom() => non_neg_integer()}}
  def totals(%Poll{} = poll) do
    poll = Repo.preload(poll, :options)

    counts =
      from(v in Vote,
        where: v.poll_id == ^poll.id,
        group_by: [v.option_id, v.answer],
        select: {v.option_id, v.answer, count(v.id)}
      )
      |> Repo.all()

    Map.new(poll.options, fn option ->
      {to_string(option.id),
       Map.new(Vote.answers(), fn answer ->
         {answer,
          Enum.find_value(counts, 0, fn {option_id, a, n} ->
            if option_id == option.id and a == answer, do: n
          end)}
       end)}
    end)
  end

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

  # ---------------------------------------------------------------------------

  defp stringify(params), do: Map.new(params, fn {k, v} -> {to_string(k), v} end)

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
