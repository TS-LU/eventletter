defmodule Keila.Polls.Open do
  @moduledoc """
  Open date polls: everybody with the link can answer, without
  being a contact.

  A date poll is open when it has a row in `poll_open_settings`. It then takes
  no invited participants, and its answers are kept apart from contacts in
  `poll_open_responses` and `poll_open_votes`.

  ## End and deletion

  The poll ends at `closes_at` or when it is closed, whichever comes first (see
  `ended_at/1`). A poll past its closing time keeps the state `:open`, so the
  state alone never tells. The answers are deleted `retention_days` after the
  end by `Keila.Polls.OpenPurgeWorker`. Until then every function that reads
  them compares the time itself, so a late job shows nothing.

  ## Switch

  `config :keila, Keila.Polls.Open, enabled: false` switches open polls off.
  There is no environment variable on purpose. Reading, deleting and the
  deletion job work regardless of the switch.

  ## Locks

  Always in this order: the poll, its settings, an answer. New answers share
  the lock on the poll and then wait for each other at the settings, so the
  maximum of answers holds and nothing changes while an answer is checked.
  """
  use Keila.Repo
  require Logger
  import Keila.Polls.OpenResponse, only: [is_link_key: 1]

  alias Keila.{PersonalLinks, Polls, Privacy, ProjectSettings}

  alias Keila.Polls.{
    NoticeMark,
    OpenMailer,
    OpenResponse,
    OpenSettings,
    OpenVote,
    Participant,
    Poll,
    Vote
  }

  @day 24 * 3600
  # The number of answers is kept after the deletion only from here on
  @min_final_count 5
  # People with the public link see the counts of a date only from here on
  @min_public_answers 5
  # Seconds after the end until then, for answers and deletions still being saved
  @public_totals_delay 60
  # An answer that is stored this long after its deletion date is overdue
  @overdue_after @day
  @purge_batch 200
  # An address is deleted so many days after the end at the latest
  @address_days 14
  # and so many hours after the answer when it is not confirmed
  @unconfirmed_hours 48
  # A change of these can turn an answer into sensitive data
  @asked_about [:title, :description, :location, :online_meeting_url, :options]

  @doc "Whether this version offers open polls."
  @spec enabled?() :: boolean()
  def enabled?, do: Application.get_env(:keila, __MODULE__, [])[:enabled] == true

  # ---------------------------------------------------------------------------
  # Settings
  # ---------------------------------------------------------------------------

  @doc "The settings of an open poll, or `nil` when people are invited."
  @spec settings(Poll.t()) :: OpenSettings.t() | nil
  def settings(%Poll{id: poll_id}), do: Repo.get_by(OpenSettings, poll_id: poll_id)

  @doc "Like `settings/1`, locked until the end of the transaction."
  @spec lock_settings(Poll.t()) :: OpenSettings.t() | nil
  def lock_settings(%Poll{id: poll_id}) do
    from(s in OpenSettings, where: s.poll_id == ^poll_id, lock: "FOR UPDATE") |> Repo.one()
  end

  @doc """
  Makes a draft date poll without invited people an open poll. Without a
  closing time, or with one after the last date, the poll ends at the last
  date.
  """
  @spec make_open(Poll.t()) ::
          {:ok, OpenSettings.t()} | {:error, atom() | Ecto.Changeset.t(Poll.t())}
  def make_open(%Poll{} = poll) do
    locked_poll(poll.id, "FOR UPDATE", fn poll ->
      existing = settings(poll)
      invited = from(p in Participant, where: p.poll_id == ^poll.id)

      cond do
        not enabled?() ->
          {:error, :disabled}

        poll.state != :draft ->
          {:error, :invalid_state}

        poll.kind != :date ->
          {:error, :not_a_date_poll}

        existing ->
          {:ok, existing}

        Repo.exists?(invited) ->
          {:error, :has_participants}

        true ->
          settings = %OpenSettings{poll_id: poll.id, public_key: OpenSettings.new_public_key()}

          changeset =
            poll |> change(closes_at: default_end(poll)) |> validate_poll(settings)

          with {:ok, _poll} <- Repo.update(changeset), do: Repo.insert(settings)
      end
    end)
  end

  defp default_end(poll) do
    case {poll.closes_at, last_date(poll.options)} do
      {closes_at, nil} -> closes_at
      {nil, last} -> last
      {closes_at, last} -> earlier(closes_at, last)
    end
  end

  @typedoc """
  What an organiser changes together with the poll:

    * `:audience` - `:open` or `:invited`; without it the poll stays as it is
    * `:settings` - see `Keila.Polls.OpenSettings.changeset/2`
    * `:sensitive_answer` - the answer to the question about special categories
      of data, or `nil` if it was not answered in this form
    * `:user_id` - who answered it
  """
  @type changes :: %{
          optional(:audience) => :open | :invited | nil,
          optional(:settings) => map(),
          optional(:sensitive_answer) => :no | :yes | :unsure | nil,
          optional(:user_id) => Keila.Auth.User.id() | nil
        }

  @doc """
  The settings that the poll has with this audience, `nil` for invited people.
  Changes nothing but the settings of a draft that goes back to invited people.
  Runs in the transaction that saves the poll, with both rows locked.
  """
  @spec choose_audience(Poll.t(), OpenSettings.t() | nil, :open | :invited | nil) ::
          {:ok, OpenSettings.t() | nil} | {:error, atom()}
  def choose_audience(_poll, settings, nil), do: {:ok, settings}
  def choose_audience(_poll, nil, :invited), do: {:ok, nil}
  def choose_audience(_poll, %OpenSettings{} = settings, :open), do: {:ok, settings}

  def choose_audience(%Poll{state: :draft}, %OpenSettings{} = settings, :invited) do
    Repo.delete!(settings)
    {:ok, nil}
  end

  def choose_audience(_poll, _settings, :invited), do: {:error, :invalid_state}

  def choose_audience(%Poll{} = poll, nil, :open) do
    case audience_lock(poll) do
      nil -> {:ok, %OpenSettings{public_key: OpenSettings.new_public_key()}}
      reason -> {:error, reason}
    end
  end

  @doc """
  Why a poll for invited people cannot become an open poll, or `nil` if it can.
  Missing privacy details are no reason; they only keep it from being opened.
  """
  @spec audience_lock(Poll.t()) ::
          nil
          | :disabled
          | :invalid_state
          | :not_a_date_poll
          | :special_purpose
          | :has_participants
  def audience_lock(%Poll{} = poll) do
    cond do
      not enabled?() ->
        :disabled

      poll.state != :draft ->
        :invalid_state

      poll.kind != :date ->
        :not_a_date_poll

      Privacy.art9_required?(poll.project_id) ->
        :special_purpose

      poll.id && Repo.exists?(from(p in Participant, where: p.poll_id == ^poll.id)) ->
        :has_participants

      true ->
        nil
    end
  end

  @doc """
  Checks the changes of the poll together with those of its settings. Returns
  both changesets; the one of the poll is invalid when either of them is, so
  that nothing is saved in part.

  Without a closing time the poll ends at its last date. When the title, the
  texts, the place or the dates change, the question about special categories
  of data has to be answered again. A draft can be saved without the answer. A
  running poll cannot: it would take no answers until somebody notices. The
  error of the poll then has the validation `:ask_again`.
  """
  @spec prepare(Ecto.Changeset.t(Poll.t()), OpenSettings.t() | nil, changes()) ::
          {Ecto.Changeset.t(Poll.t()), Ecto.Changeset.t(OpenSettings.t()) | nil}
  def prepare(changeset, nil, _changes), do: {changeset, nil}

  def prepare(changeset, %OpenSettings{} = settings, changes) do
    changeset = changeset |> put_end() |> validate_poll(settings)
    answer = changes[:sensitive_answer]
    changed? = Enum.any?(@asked_about, &Map.has_key?(changeset.changes, &1))

    settings_changeset = OpenSettings.changeset(settings, changes[:settings] || %{})

    settings_changeset =
      cond do
        answer -> put_sensitive_answer(settings_changeset, answer, changes[:user_id])
        changed? -> put_sensitive_answer(settings_changeset, nil, nil)
        true -> settings_changeset
      end

    changeset =
      if changed? and is_nil(answer) and changeset.data.state == :open,
        do: add_error(changeset, :sensitive_answer, "is missing", validation: :ask_again),
        else: changeset

    if settings_changeset.valid?,
      do: {changeset, settings_changeset},
      else: {add_error(changeset, :open_settings, "is invalid"), settings_changeset}
  end

  @doc "Saves the settings from `prepare/3` for the poll."
  @spec save_settings(Ecto.Changeset.t(OpenSettings.t()) | nil, Poll.t()) ::
          {:ok, OpenSettings.t() | nil} | {:error, Ecto.Changeset.t(OpenSettings.t())}
  def save_settings(nil, _poll), do: {:ok, nil}

  def save_settings(changeset, %Poll{id: poll_id}),
    do: changeset |> put_change(:poll_id, poll_id) |> Repo.insert_or_update()

  # Without a date there is no end to fall back on; the closing time is then
  # reported as missing.
  defp put_end(changeset) do
    last = changeset |> get_assoc(:options, :struct) |> last_date()

    if is_nil(get_field(changeset, :closes_at)) and last,
      do: put_change(changeset, :closes_at, last),
      else: changeset
  end

  defp put_sensitive_answer(changeset, answer, user_id) do
    change(changeset,
      sensitive_answer: answer,
      sensitive_answered_at: answer && seconds(DateTime.utc_now()),
      sensitive_answered_by_id: user_id
    )
  end

  @doc "Makes a draft a poll for invited people again."
  @spec make_invited(Poll.t()) :: :ok | {:error, atom()}
  def make_invited(%Poll{} = poll) do
    locked_poll(poll.id, "FOR UPDATE", fn
      %Poll{state: :draft} = poll ->
        {:ok, Repo.delete_all(from(s in OpenSettings, where: s.poll_id == ^poll.id))}

      _poll ->
        {:error, :invalid_state}
    end)
    |> ok()
  end

  @doc "Changes the settings, see `Keila.Polls.OpenSettings.changeset/2`."
  @spec update_settings(Poll.t(), map()) ::
          {:ok, OpenSettings.t()} | {:error, atom() | Ecto.Changeset.t(OpenSettings.t())}
  def update_settings(%Poll{} = poll, params) do
    with_settings(poll, "FOR UPDATE", fn _poll, settings ->
      settings |> OpenSettings.changeset(params) |> Repo.update()
    end)
  end

  @doc """
  Stores the organiser's answer to the question whether taking part or an
  answer can reveal special categories of data (Art. 9 GDPR). Only `:no` lets
  the poll be answered.
  """
  @spec answer_sensitive_question(Poll.t(), :no | :yes | :unsure, Keila.Auth.User.id() | nil) ::
          {:ok, OpenSettings.t()} | {:error, atom() | Ecto.Changeset.t(OpenSettings.t())}
  def answer_sensitive_question(%Poll{} = poll, answer, user_id) do
    with_settings(poll, "FOR UPDATE", fn _poll, settings ->
      if answer in OpenSettings.sensitive_answers() do
        settings |> change() |> put_sensitive_answer(answer, user_id) |> Repo.update()
      else
        {:error, :invalid_answer}
      end
    end)
  end

  @doc "Replaces the key of the public link, so that the old link stops working."
  @spec renew_public_key(Poll.t()) :: {:ok, OpenSettings.t()} | {:error, atom()}
  def renew_public_key(%Poll{} = poll) do
    with_settings(poll, "FOR UPDATE", fn _poll, settings ->
      settings |> change(public_key: OpenSettings.new_public_key()) |> Repo.update()
    end)
  end

  @doc """
  Gives the copy of an open poll the same settings with a new link. The
  question about special categories is asked again. Does nothing for other
  polls.
  """
  @spec copy_settings(Poll.t(), Poll.t()) :: :ok
  def copy_settings(%Poll{} = poll, %Poll{} = copy) do
    if settings = settings(poll) do
      %OpenSettings{poll_id: copy.id, public_key: OpenSettings.new_public_key()}
      |> Map.merge(
        Map.take(settings, [:show_totals, :retention_days, :retention_reason, :max_responses])
      )
      |> Repo.insert!()
    end

    :ok
  end

  # ---------------------------------------------------------------------------
  # Rules of the poll
  # ---------------------------------------------------------------------------

  @doc """
  Adds the rules of open polls to a changeset of the poll; without settings the
  changeset stays as it is. Answers are never anonymous, nobody sees the names
  of others or leaves a remark, and there is an end, at the latest at the last
  date. From the first answer on the end can only be moved to an earlier time,
  because people were told when their answer is deleted.
  """
  @spec validate_poll(Ecto.Changeset.t(Poll.t()), OpenSettings.t() | nil, DateTime.t()) ::
          Ecto.Changeset.t(Poll.t())
  def validate_poll(changeset, settings, now \\ DateTime.utc_now())
  def validate_poll(changeset, nil, _now), do: changeset

  def validate_poll(changeset, %OpenSettings{} = settings, now) do
    changeset =
      Enum.reduce([:anonymous, :show_names, :allow_remarks], changeset, fn field, changeset ->
        if get_field(changeset, field),
          do: add_error(changeset, field, "is not available", validation: :open_poll),
          else: changeset
      end)

    changeset
    |> validate_required([:closes_at])
    |> validate_dates_left()
    |> validate_end(settings, now)
  end

  # Without a date there would be no latest end either.
  defp validate_dates_left(%{data: %{state: :open}} = changeset) do
    if get_assoc(changeset, :options, :struct) == [],
      do: add_error(changeset, :options, "needs at least one date", validation: :no_dates),
      else: changeset
  end

  defp validate_dates_left(changeset), do: changeset

  defp validate_end(changeset, settings, now) do
    closes_at = get_field(changeset, :closes_at)
    last = changeset |> get_assoc(:options, :struct) |> last_date()
    moved? = Map.has_key?(changeset.changes, :closes_at)

    cond do
      is_nil(closes_at) ->
        changeset

      last && DateTime.after?(closes_at, last) ->
        add_error(changeset, :closes_at, "is after the last date", validation: :after_last_date)

      (moved? and settings.first_response_at) &&
          DateTime.after?(closes_at, changeset.data.closes_at) ->
        add_error(changeset, :closes_at, "can only be moved to an earlier time",
          validation: :answered
        )

      # An end in the past would bring the deletion forward unnoticed.
      moved? and changeset.data.state == :open and not DateTime.after?(closes_at, now) ->
        add_error(changeset, :closes_at, "is in the past", validation: :past)

      true ->
        changeset
    end
  end

  defp last_date([]), do: nil

  defp last_date(options),
    do: options |> Enum.map(& &1.starts_at) |> Enum.reject(&is_nil/1) |> latest()

  defp latest([]), do: nil
  defp latest(dates), do: Enum.max(dates, DateTime)

  @doc """
  Whether a draft may be opened: `:ok` also for polls with invited people.
  """
  @spec check_opening(Poll.t(), DateTime.t()) ::
          :ok | {:error, :disabled | :not_ready | :invalid_open_poll}
  def check_opening(%Poll{} = poll, now \\ DateTime.utc_now()) do
    settings = lock_settings(poll)

    cond do
      is_nil(settings) -> :ok
      not enabled?() -> {:error, :disabled}
      missing(poll, settings, now) != [] -> {:error, :not_ready}
      not validate_poll(change(poll), settings, now).valid? -> {:error, :invalid_open_poll}
      not DateTime.after?(poll.closes_at, now) -> {:error, :invalid_open_poll}
      true -> :ok
    end
  end

  @doc """
  What keeps the poll from being answered, as a list of names. Checked on every
  request, because each of them can also appear while the poll runs:

    * the fields of `Keila.Privacy.missing/1` and `:privacy_url`
    * `:special_purpose` - the project has a purpose that makes taking part a
      special category of data
    * `:sensitive_question` - the question about the poll is not answered
    * `:sensitive` - it was answered with "yes" or "not sure"
    * `:no_dates` - there is no date to answer
    * `:demo` - the instance is a public demo
    * `:deletion_overdue` - answers in this instance are kept too long, so the
      deletion job does not run
  """
  @spec missing(Poll.t(), DateTime.t()) :: [atom()]
  def missing(%Poll{} = poll, now \\ DateTime.utc_now()),
    do: missing(poll, settings(poll) || %OpenSettings{}, now)

  defp missing(poll, settings, now) do
    project = ProjectSettings.get_or_new(poll.project_id)

    blocked =
      [
        special_purpose: Privacy.art9_required?(project),
        sensitive_question: is_nil(settings.sensitive_answer),
        sensitive: settings.sensitive_answer in [:yes, :unsure],
        no_dates: Repo.preload(poll, :options).options == [],
        demo: Keila.Demo.enabled?(),
        deletion_overdue: overdue?(now)
      ]

    missing_details(project) ++ for {name, true} <- blocked, do: name
  end

  @doc "The privacy details that the project still has to enter, a part of `missing/2`."
  @spec missing_details(ProjectSettings.Settings.t() | Keila.Projects.Project.id()) :: [atom()]
  def missing_details(%ProjectSettings.Settings{} = project) do
    no_url? = project.privacy_url in [nil, ""]
    Privacy.missing(project) ++ if(no_url?, do: [:privacy_url], else: [])
  end

  def missing_details(project_id),
    do: project_id |> ProjectSettings.get_or_new() |> missing_details()

  @doc "Whether the poll takes answers from everybody with the link now."
  @spec open?(Poll.t(), DateTime.t()) :: boolean()
  def open?(%Poll{} = poll, now \\ DateTime.utc_now()),
    do: check_open(poll, settings(poll), now) == :ok

  defp check_open(poll, settings, now) do
    cond do
      not enabled?() -> {:error, :disabled}
      is_nil(settings) -> {:error, :not_an_open_poll}
      poll.state != :open or ended?(poll, now) -> {:error, :poll_closed}
      missing(poll, settings, now) != [] -> {:error, :not_ready}
      true -> :ok
    end
  end

  # ---------------------------------------------------------------------------
  # End and deletion date
  # ---------------------------------------------------------------------------

  @doc "The end of the poll: its closing time or the time it was closed, whichever is earlier."
  @spec ended_at(Poll.t()) :: DateTime.t() | nil
  def ended_at(%Poll{closes_at: closes_at, closed_at: nil}), do: closes_at
  def ended_at(%Poll{closes_at: nil, closed_at: closed_at}), do: closed_at

  def ended_at(%Poll{closes_at: closes_at, closed_at: closed_at}),
    do: earlier(closes_at, closed_at)

  @doc "Whether the poll has ended. A draft has not begun and never ends."
  @spec ended?(Poll.t(), DateTime.t()) :: boolean()
  def ended?(poll, now \\ DateTime.utc_now())
  def ended?(%Poll{state: :draft}, _now), do: false

  def ended?(%Poll{} = poll, now) do
    ended_at = ended_at(poll)
    not is_nil(ended_at) and not DateTime.before?(now, ended_at)
  end

  @doc "When the answers are deleted."
  @spec delete_after(Poll.t(), OpenSettings.t()) :: DateTime.t() | nil
  def delete_after(%Poll{} = poll, %OpenSettings{retention_days: days}) do
    ended_at = ended_at(poll)
    ended_at && DateTime.add(ended_at, days * @day, :second)
  end

  defp earlier(a, b), do: Enum.min([a, b], DateTime)

  # Settings of the polls whose answers had to be deleted at `time`: the same
  # as `delete_after/2`, for the database.
  defp due(time) do
    from(s in OpenSettings,
      join: p in Poll,
      on: p.id == s.poll_id,
      as: :poll,
      where: p.state != :draft,
      where:
        fragment(
          "least(?, ?) + make_interval(days => ?)",
          p.closes_at,
          p.closed_at,
          s.retention_days
        ) <= type(^seconds(time), :utc_datetime)
    )
  end

  @doc "The number of polls that keep answers or addresses past their time at all."
  @spec due_count(DateTime.t()) :: non_neg_integer()
  def due_count(now \\ DateTime.utc_now()), do: now |> past_time() |> Repo.aggregate(:count)

  # Polls with answers or addresses that had to be deleted a day ago
  defp overdue(now), do: now |> DateTime.add(-@overdue_after, :second) |> past_time()

  # Polls with answers or addresses that had to be deleted at `time`
  defp past_time(time) do
    addresses = time |> due_addresses() |> select([r], %{poll_id: r.poll_id})

    answers =
      time
      |> due()
      |> where([], exists(responses_of_poll()))
      |> select([s], %{poll_id: s.poll_id})

    from(p in subquery(union(answers, ^addresses)), select: p.poll_id)
  end

  defp responses_of_poll, do: from(r in OpenResponse, where: r.poll_id == parent_as(:poll).id)

  @doc "Hours after which an address is deleted when it was not confirmed."
  @spec unconfirmed_address_hours() :: pos_integer()
  def unconfirmed_address_hours, do: @unconfirmed_hours

  @doc "Days after the end of a poll until which an address may be kept at the longest."
  @spec address_days(OpenSettings.t()) :: non_neg_integer()
  def address_days(%OpenSettings{retention_days: days}), do: min(days, @address_days)

  @doc """
  When the addresses of a poll are deleted at the latest: 14 days after the end,
  or with the answers if that is earlier.
  """
  @spec address_until(Poll.t(), OpenSettings.t()) :: DateTime.t() | nil
  def address_until(%Poll{} = poll, %OpenSettings{} = settings),
    do: delete_after(poll, %OpenSettings{retention_days: address_days(settings)})

  @doc """
  Whether the answer has an address that may still be used. From the time of its
  deletion on it may not, also when it is still stored.
  """
  @spec address_kept?(OpenResponse.t(), Poll.t(), OpenSettings.t(), DateTime.t()) :: boolean()
  def address_kept?(response, poll, settings, now \\ DateTime.utc_now())
  def address_kept?(%OpenResponse{email: nil}, _poll, _settings, _now), do: false

  def address_kept?(%OpenResponse{} = response, poll, settings, now) do
    unconfirmed_until = DateTime.add(response.inserted_at, @unconfirmed_hours, :hour)

    (response.email_confirmed_at != nil or DateTime.before?(now, unconfirmed_until)) and
      DateTime.before?(now, address_until(poll, settings))
  end

  @doc "The answers whose address has to be deleted at `time`: the same, for the database."
  @spec due_addresses(DateTime.t()) :: Ecto.Query.t()
  def due_addresses(time) do
    answered_until = time |> DateTime.add(-@unconfirmed_hours, :hour) |> seconds()

    from(r in OpenResponse,
      join: p in Poll,
      on: p.id == r.poll_id,
      join: s in OpenSettings,
      on: s.poll_id == r.poll_id,
      where: not is_nil(r.email),
      where:
        (is_nil(r.email_confirmed_at) and r.inserted_at <= ^answered_until) or
          fragment(
            "least(?, ?) + make_interval(days => least(?, ?))",
            p.closes_at,
            p.closed_at,
            s.retention_days,
            ^@address_days
          ) <= type(^seconds(time), :utc_datetime)
    )
  end

  @doc """
  Whether answers or addresses of any poll in this instance are kept a day longer
  than allowed.
  """
  @spec overdue?(DateTime.t()) :: boolean()
  def overdue?(now \\ DateTime.utc_now()), do: now |> overdue() |> Repo.exists?()

  @doc "The number of polls with such answers or addresses."
  @spec overdue_count(DateTime.t(), keyword()) :: non_neg_integer()
  def overdue_count(now \\ DateTime.utc_now(), opts \\ []),
    do: now |> overdue() |> Repo.aggregate(:count, opts)

  # ---------------------------------------------------------------------------
  # Answers
  # ---------------------------------------------------------------------------

  @doc """
  Stores the answer of a visitor. `params` holds the `"name"`, optionally
  `"email"` with `"wants_link"` or `"wants_date"`, and `"answers"`, a map of
  option ids to `"yes"`, `"maybe"` (if the poll offers it) or `"no"`. Every date gets an answer; one
  that was left out counts as `no`. An address needs a poll with a sender,
  otherwise `{:error, :no_sender}` is returned. The email with the personal link
  goes out by itself, see `Keila.Polls.OpenMailer`.

  Options:

    * `:shown` - what the form showed, see `shown/1`. If it changed since,
      nothing is stored and `{:error, :options_changed}` is returned.
    * `:link_key` - the key for the personal link, when the form already has
      one. The same key is stored only once, so a double click adds nothing and
      returns `{:error, :already_sent}`, whatever else has changed since.
    * `:now` - the time, for tests
  """
  @spec respond(Poll.t(), map(), keyword()) ::
          {:ok, OpenResponse.t()} | {:error, atom() | Ecto.Changeset.t(OpenResponse.t())}
  def respond(%Poll{} = poll, params, opts \\ []) do
    link_key = Keyword.get_lazy(opts, :link_key, &OpenResponse.new_link_key/0)

    with_settings(poll, "FOR SHARE", fn poll, settings ->
      now = locked_now(opts)

      # The key first: who sends the form again is told that the answer is saved,
      # also when the poll has ended or takes no answers any more.
      with :ok <- check_link_key(poll, settings, link_key, now),
           :ok <- check_open(poll, settings, now),
           :ok <- check_maximum(settings),
           {:ok, answers} <- parse_answers(poll, settings, params["answers"], opts[:shown]),
           {:ok, response} <- insert_response(poll, settings, params, link_key) do
        insert_votes(response, answers)
        if response.email, do: OpenMailer.queue_link(response)
        mark_for_organizers(poll)

        if is_nil(settings.first_response_at),
          do: settings |> change(first_response_at: seconds(now)) |> Repo.update!()

        {:ok, response}
      end
    end)
  end

  @doc """
  What a form for the poll shows and a person relies on: the dates, the end, how
  long answers are kept, whether others see counts, and what the poll is about.
  The form carries it, so that nobody answers another poll than the one on the
  page.
  """
  @spec shown(Poll.t()) :: [[String.t()]]
  def shown(%Poll{} = poll), do: shown(poll, settings(poll))

  @doc """
  Like `shown/1` for a poll and settings that were read together. A page passes
  what it was rendered from: read again, they could already be other terms.
  """
  @spec shown(Poll.t(), OpenSettings.t()) :: [[String.t()]]
  def shown(%Poll{} = poll, %OpenSettings{} = settings) do
    terms = "#{poll.closes_at}|#{settings.retention_days}|#{settings.show_totals}"
    Polls.shown_options(poll) ++ [["terms", terms], ["details", details_fingerprint(poll)]]
  end

  defp details_fingerprint(poll) do
    details = Jason.encode!([poll.title, poll.location, poll.description])
    :sha256 |> :crypto.hash(details) |> Base.url_encode64(padding: false)
  end

  # Read while the poll is locked: an answer that waited for the lock past the
  # end is too late.
  defp locked_now(opts), do: Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

  # From the deletion date on, an answer that is still stored counts as deleted.
  defp check_link_key(%Poll{id: poll_id} = poll, settings, key, now) when is_link_key(key) do
    from(r in OpenResponse, where: r.link_key == ^key, select: r.poll_id)
    |> Repo.one(log: false)
    |> case do
      nil -> :ok
      ^poll_id -> if past_deletion?(poll, settings, now), do: :ok, else: {:error, :already_sent}
      _other_poll -> {:error, :invalid_answer}
    end
  end

  defp check_link_key(_poll, _settings, _key, _now), do: {:error, :invalid_answer}

  defp check_maximum(settings) do
    count =
      Repo.aggregate(from(r in OpenResponse, where: r.poll_id == ^settings.poll_id), :count)

    if count >= settings.max_responses, do: {:error, :full}, else: :ok
  end

  # What people enter stays out of the log, also with `LOG_LEVEL=debug`.
  defp insert_response(poll, settings, params, link_key) do
    changeset = OpenResponse.creation_changeset(params)

    with :ok <- check_address(poll, settings, changeset) do
      changeset
      |> change(poll_id: poll.id, link_key: link_key)
      |> unique_constraint(:link_key)
      |> Repo.insert(log: false)
    end
  end

  # Nobody is promised an email that cannot come. When the answers are deleted
  # at the end, no address is left once the date is fixed.
  defp check_address(poll, settings, changeset) do
    link? = get_field(changeset, :wants_link)
    date? = get_field(changeset, :wants_date)

    cond do
      not link? and not date? -> :ok
      is_nil(poll.sender_id) -> {:error, :no_sender}
      date? and not date_emails?(poll, settings) -> {:error, :invalid_answer}
      true -> :ok
    end
  end

  @doc "Whether people can leave an address, because the poll has a sender."
  @spec emails?(Poll.t()) :: boolean()
  def emails?(%Poll{sender_id: sender_id}), do: not is_nil(sender_id)

  @doc "Whether people can ask to be told the date."
  @spec date_emails?(Poll.t(), OpenSettings.t()) :: boolean()
  def date_emails?(%Poll{} = poll, %OpenSettings{retention_days: days}),
    do: emails?(poll) and days > 0

  defp insert_votes(response, answers) do
    rows =
      for {option_id, answer} <- answers,
          do: %{response_id: response.id, option_id: option_id, answer: answer}

    Repo.insert_all(OpenVote, rows, log: false)
  end

  @doc """
  Changes the name and the answers of a response while the poll takes answers.
  Takes the options `:shown` and `:now` of `respond/3`.
  """
  @spec change_response(OpenResponse.t(), map(), keyword()) ::
          {:ok, OpenResponse.t()} | {:error, atom() | Ecto.Changeset.t(OpenResponse.t())}
  def change_response(%OpenResponse{} = response, params, opts \\ []) do
    with_settings(%Poll{id: response.poll_id}, "FOR SHARE", fn poll, settings ->
      now = locked_now(opts)

      with :ok <- check_open(poll, settings, now),
           {:ok, response} <- lock_response(poll, response.id),
           {:ok, answers} <- parse_answers(poll, settings, params["answers"], opts[:shown]),
           {:ok, response} <-
             response |> OpenResponse.update_changeset(params) |> Repo.update(log: false) do
        Repo.delete_all(from(v in OpenVote, where: v.response_id == ^response.id))
        insert_votes(response, answers)
        mark_for_organizers(poll)
        {:ok, response}
      end
    end)
  end

  # The poll is marked as a whole, see `Keila.Polls.OrganizerNotice`.
  defp mark_for_organizers(%Poll{notify_organizers: true, id: poll_id}),
    do: Repo.insert_all(NoticeMark, [%{poll_id: poll_id}], on_conflict: :nothing)

  defp mark_for_organizers(_poll), do: :ok

  defp lock_response(poll, id) do
    from(r in OpenResponse, where: r.poll_id == ^poll.id and r.id == ^id, lock: "FOR UPDATE")
    |> Repo.one()
    |> case do
      nil -> {:error, :not_found}
      response -> {:ok, response}
    end
  end

  # One answer for each date of the poll, or an error.
  defp parse_answers(poll, settings, answers, shown) when is_map(answers) or is_nil(answers) do
    answers = answers || %{}
    ids = Enum.map(poll.options, &to_string(&1.id))
    valid = Map.new(Vote.answers(), &{to_string(&1), &1})
    offered = Poll.answers(poll)

    parsed =
      for option <- poll.options do
        value = Map.get(answers, to_string(option.id))
        {option.id, if(value in [nil, ""], do: :no, else: Map.get(valid, value))}
      end

    cond do
      shown && shown != shown(poll, settings) ->
        {:error, :options_changed}

      Enum.any?(Map.keys(answers), &(&1 not in ids)) ->
        {:error, :invalid_answer}

      Enum.any?(parsed, fn {_id, answer} -> is_nil(answer) end) ->
        {:error, :invalid_answer}

      Enum.any?(parsed, fn {_id, answer} -> answer not in offered end) ->
        {:error, :maybe_not_offered}

      true ->
        {:ok, parsed}
    end
  end

  defp parse_answers(_poll, _settings, _answers, _shown), do: {:error, :invalid_answer}

  @doc """
  The answers of a poll for organisers, oldest first, with their `votes`. Empty
  from the deletion date on, also when they are still stored.
  """
  @spec list_responses(Poll.t(), DateTime.t()) :: [OpenResponse.t()]
  def list_responses(%Poll{} = poll, now \\ DateTime.utc_now()) do
    if readable?(poll, now) do
      from(r in OpenResponse,
        where: r.poll_id == ^poll.id,
        order_by: [asc: r.inserted_at, asc: r.id],
        preload: :votes
      )
      |> Repo.all()
    else
      []
    end
  end

  @doc "One answer of the poll with its `votes`, or `nil`, also from the deletion date on."
  @spec get_response(Poll.t(), OpenResponse.id(), DateTime.t()) :: OpenResponse.t() | nil
  def get_response(%Poll{} = poll, id, now \\ DateTime.utc_now()) do
    if readable?(poll, now) do
      from(r in OpenResponse, where: r.poll_id == ^poll.id and r.id == ^id, preload: :votes)
      |> Repo.one()
    end
  rescue
    Ecto.Query.CastError -> nil
  end

  defp readable?(%Poll{id: poll_id} = poll, now), do: answers_kept([poll], now)[poll_id] == true

  # ---------------------------------------------------------------------------
  # Public page and personal link
  # ---------------------------------------------------------------------------

  @link_purpose "open-poll-answer"
  # A link of its own: the page shows the other one to everybody who answers,
  # so it proves nothing about the address.
  @email_link_purpose "open-poll-email"
  # 16 random bytes in Base64, see `OpenSettings.new_public_key/0`
  @key_format ~r/\A[A-Za-z0-9_-]{22}\z/

  @doc """
  The poll behind a public link with its settings, or `nil`. A draft has no
  public page. The key stays out of the log.
  """
  @spec get_by_public_key(term()) :: {Poll.t(), OpenSettings.t()} | nil
  def get_by_public_key(key) do
    if key?(key) do
      from(p in Poll,
        join: s in OpenSettings,
        on: s.poll_id == p.id,
        where: s.public_key == ^key and p.state != :draft,
        select: {p, s}
      )
      |> Repo.one(log: false)
      |> with_options()
    end
  end

  @doc """
  What the public page of a poll shows: `:open` takes answers, `:full` has
  reached its maximum, `:ended` is over, `:unavailable` is locked for one of the
  reasons of `missing/2`.
  """
  @spec page_state(Poll.t(), OpenSettings.t(), DateTime.t()) ::
          :open | :full | :ended | :unavailable
  def page_state(%Poll{} = poll, %OpenSettings{} = settings, now \\ DateTime.utc_now()) do
    cond do
      not enabled?() or missing(poll, settings, now) != [] -> :unavailable
      poll.state != :open or ended?(poll, now) -> :ended
      check_maximum(settings) != :ok -> :full
      true -> :open
    end
  end

  @doc "The personal link of an answer: whoever has it can change and delete the answer."
  @spec answer_url(OpenResponse.t()) :: String.t()
  def answer_url(%OpenResponse{} = response), do: url(response, :link, @link_purpose)

  @doc """
  The personal link that is only in the email. Who opens it can also confirm the
  address or report that the answer is not theirs.
  """
  @spec email_url(OpenResponse.t()) :: String.t()
  def email_url(%OpenResponse{} = response), do: url(response, :email_link, @email_link_purpose)

  defp url(%OpenResponse{link_key: link_key}, action, purpose) when is_link_key(link_key) do
    key = Base.url_encode64(link_key, padding: false)
    hmac = PersonalLinks.hmac(purpose, key, 0)
    KeilaWeb.Router.Helpers.public_open_poll_url(KeilaWeb.Endpoint, action, key, hmac)
  end

  @doc "The id of the answer behind a personal link, or `:error`."
  @spec verify_answer_link(term(), term()) :: {:ok, OpenResponse.id()} | :error
  def verify_answer_link(key, hmac), do: verify_link(@link_purpose, key, hmac)

  @doc "The id of the answer behind the link of the email, or `:error`."
  @spec verify_email_link(term(), term()) :: {:ok, OpenResponse.id()} | :error
  def verify_email_link(key, hmac), do: verify_link(@email_link_purpose, key, hmac)

  defp verify_link(purpose, key, hmac) when is_binary(hmac) do
    with true <- key?(key),
         true <- Plug.Crypto.secure_compare(PersonalLinks.hmac(purpose, key, 0), hmac),
         {:ok, link_key} <- Base.url_decode64(key, padding: false),
         %OpenResponse{id: id} <- get_by_link_key(link_key) do
      {:ok, id}
    else
      _ -> :error
    end
  end

  defp verify_link(_purpose, _key, _hmac), do: :error

  @doc """
  Confirms that the answer belongs to the person who got its email. The address
  is kept only if it is still needed for the date, and that email is queued at
  once when the date is fixed already. Possible as long as the answer is stored,
  also after the end.
  """
  @spec confirm_email(Poll.t(), OpenResponse.id(), DateTime.t()) :: :ok | {:error, atom()}
  def confirm_email(%Poll{} = poll, id, now \\ DateTime.utc_now()) do
    # The lock on the poll: a date that is being fixed is seen here, or this
    # confirmation is seen there.
    locked_poll(poll.id, "FOR SHARE", fn poll ->
      with {:ok, response} <- lock_response(poll, id) do
        if is_nil(response.email_confirmed_at), do: confirm_locked(poll, response, now)
        {:ok, response}
      end
    end)
    |> ok()
  end

  defp confirm_locked(poll, response, now) do
    kept? = address_kept?(response, poll, settings(poll), now)
    response = response |> change(email_confirmed_at: seconds(now)) |> Repo.update!()

    cond do
      not kept? or not response.wants_date -> OpenMailer.forget([response.id])
      poll.chosen_option_id -> OpenMailer.queue_date(response)
      true -> :ok
    end
  end

  @doc """
  Deletes an answer that somebody else gave with the address of the person who
  got its email. Organisers see how many were reported.
  """
  @spec report_response(Poll.t(), OpenResponse.id(), DateTime.t()) :: :ok | {:error, atom()}
  def report_response(%Poll{} = poll, id, now \\ DateTime.utc_now()) do
    delete_one(poll, id, now, "reported as not theirs and deleted", fn settings ->
      from(s in OpenSettings, where: s.id == ^settings.id)
      |> Repo.update_all(inc: [reported_count: 1])
    end)
  end

  @doc "The answer stored under a link key, or `nil`."
  @spec get_by_link_key(binary()) :: OpenResponse.t() | nil
  def get_by_link_key(link_key) when is_link_key(link_key) do
    from(r in OpenResponse, where: r.link_key == ^link_key) |> Repo.one(log: false)
  end

  @doc """
  An answer with its `votes`, its poll and the settings, for the person who
  gave it. `nil` from the deletion date on, also when it is still stored.
  """
  @spec get_own_response(OpenResponse.id(), DateTime.t()) ::
          {OpenResponse.t(), Poll.t(), OpenSettings.t()} | nil
  def get_own_response(id, now \\ DateTime.utc_now()) do
    with %OpenResponse{} = response <-
           Repo.one(from(r in OpenResponse, where: r.id == ^id, preload: :votes)),
         [{poll, settings}] <- with_their_settings([%Poll{id: response.poll_id}]),
         true <- kept?(poll, settings, now) do
      {response, Repo.preload(poll, :options), settings}
    else
      _ -> nil
    end
  end

  defp key?(key), do: is_binary(key) and key =~ @key_format

  defp with_options({poll, settings}), do: {Repo.preload(poll, :options), settings}
  defp with_options(nil), do: nil

  # The polls are read again: the caller may hold one from before it was closed.
  defp with_their_settings(polls) do
    ids = Enum.map(polls, & &1.id)

    from(p in Poll,
      join: s in OpenSettings,
      on: s.poll_id == p.id,
      where: p.id in ^ids,
      select: {p, s}
    )
    |> Repo.all()
  end

  defp kept?(%Poll{state: :draft}, _settings, _now), do: true

  defp kept?(poll, settings, now), do: not past_deletion?(poll, settings, now)

  defp past_deletion?(poll, settings, now) do
    delete_after = delete_after(poll, settings)
    not is_nil(delete_after) and not DateTime.before?(now, delete_after)
  end

  # ---------------------------------------------------------------------------
  # Counts
  # ---------------------------------------------------------------------------

  @doc """
  Which of the polls are open to everybody with the link, and whether their
  answers are still kept: `%{poll_id => boolean}`. From the deletion date on it
  is `false`, also when they are still stored. Other polls have no entry.
  """
  @spec answers_kept([Poll.t()], DateTime.t()) :: %{Poll.id() => boolean()}
  def answers_kept(polls, now \\ DateTime.utc_now()) do
    for {poll, settings} <- with_their_settings(polls),
        into: %{},
        do: {poll.id, kept?(poll, settings, now)}
  end

  @doc """
  From how many answers on their number may be kept after the deletion, also in
  files that stay.
  """
  @spec min_final_count() :: pos_integer()
  def min_final_count, do: @min_final_count

  @doc """
  The number of answers per open poll, for organisers. From the deletion date on
  only the number that was kept, or `nil` if there is none. Other polls have no
  entry.
  """
  @spec answer_counts([Poll.t()], DateTime.t()) :: %{Poll.id() => non_neg_integer() | nil}
  def answer_counts(polls, now \\ DateTime.utc_now()) do
    polls = with_their_settings(polls)
    ids = for {poll, settings} <- polls, kept?(poll, settings, now), do: poll.id

    counts =
      from(r in OpenResponse,
        where: r.poll_id in ^ids,
        group_by: r.poll_id,
        select: {r.poll_id, count(r.id)}
      )
      |> Repo.all()
      |> Map.new()

    Map.new(polls, fn {poll, settings} ->
      {poll.id, if(poll.id in ids, do: Map.get(counts, poll.id, 0), else: settings.final_count)}
    end)
  end

  @doc """
  The stored answers of open polls as `{poll_id, option_id, answer, count}`. It
  does not look at the deletion date; use `Keila.Polls.totals/1`.
  """
  @spec vote_counts([Poll.id()]) :: [{Poll.id(), term(), atom(), pos_integer()}]
  def vote_counts(poll_ids) do
    from(v in OpenVote,
      join: r in OpenResponse,
      on: r.id == v.response_id,
      where: r.poll_id in ^poll_ids,
      group_by: [r.poll_id, v.option_id, v.answer],
      select: {r.poll_id, v.option_id, v.answer, count()}
    )
    |> Repo.all()
  end

  @doc "From how many answers on people with the public link see the counts of a date."
  @spec min_public_answers() :: pos_integer()
  def min_public_answers, do: @min_public_answers

  @doc """
  The open polls of a project that were answered last, with the time of the last
  answer and the number of answers. Archived polls and answers past their
  deletion date are left out.
  """
  @spec recent_answers(Keila.Projects.Project.id(), pos_integer(), DateTime.t()) :: [
          %{id: Poll.id(), title: String.t(), at: DateTime.t(), count: pos_integer()}
        ]
  def recent_answers(project_id, limit, now \\ DateTime.utc_now()) do
    past_deletion = now |> due() |> select([s], s.poll_id)

    from(r in OpenResponse,
      join: p in Poll,
      on: p.id == r.poll_id,
      where: p.project_id == ^project_id and p.state != :archived,
      where: p.id not in subquery(past_deletion),
      group_by: [p.id, p.title],
      order_by: [desc: max(r.inserted_at)],
      limit: ^limit,
      select: %{id: p.id, title: p.title, at: max(r.inserted_at), count: count(r.id)}
    )
    |> Repo.all()
  end

  @doc """
  The counts that people with the public link may see, in the form of
  `Keila.Polls.totals/1`. Nothing else may be used on a public page.

  Empty while the poll runs and for a minute after its end, because counts that
  move tell what the latest person answered, and one that was sent just before
  the end may still be on its way into the database; when the organiser does not
  show counts; from the deletion date on; and once an answer was deleted after
  the end. A date that fewer than five people have answered, for example one
  that was added late, has no entry.
  """
  @spec public_totals(Poll.t(), DateTime.t()) :: %{
          String.t() => %{atom() => non_neg_integer()}
        }
  def public_totals(%Poll{} = poll, now \\ DateTime.utc_now()) do
    with [{poll, settings}] <- with_their_settings([poll]),
         true <- ended?(poll, DateTime.add(now, -@public_totals_delay, :second)),
         true <- kept?(poll, settings, now) do
      # The settings are checked in the query that counts: an answer deleted in
      # between would show in the numbers before they are hidden.
      from(v in OpenVote,
        join: r in OpenResponse,
        on: r.id == v.response_id,
        join: s in OpenSettings,
        on: s.poll_id == r.poll_id,
        where: r.poll_id == ^poll.id and s.show_totals and is_nil(s.totals_hidden_at),
        group_by: [v.option_id, v.answer],
        select: {v.option_id, v.answer, count()}
      )
      |> Repo.all()
      |> Enum.group_by(&to_string(elem(&1, 0)), fn {_option, answer, n} -> {answer, n} end)
      |> Enum.filter(fn {_option, counts} ->
        counts |> Enum.map(&elem(&1, 1)) |> Enum.sum() >= @min_public_answers
      end)
      |> Map.new(fn {option, counts} ->
        {option, Map.merge(Map.new(Vote.answers(), &{&1, 0}), Map.new(counts))}
      end)
    else
      _ -> %{}
    end
  end

  @doc """
  Whether `public_totals/1` is empty only because the poll has just ended.
  """
  @spec public_totals_pending?(Poll.t(), OpenSettings.t(), DateTime.t()) :: boolean()
  def public_totals_pending?(poll, settings, now \\ DateTime.utc_now()) do
    settings.show_totals and is_nil(settings.totals_hidden_at) and ended?(poll, now) and
      not ended?(poll, DateTime.add(now, -@public_totals_delay, :second)) and
      kept?(poll, settings, now)
  end

  # ---------------------------------------------------------------------------
  # Deletion
  # ---------------------------------------------------------------------------

  @doc """
  Deletes one answer. Possible as long as it is stored, also after the end and
  when the poll takes no answers for another reason. The log names the internal
  id, so that an operator can repeat the deletion after restoring a backup.
  """
  @spec delete_response(Poll.t(), OpenResponse.id(), DateTime.t()) :: :ok | {:error, atom()}
  def delete_response(%Poll{} = poll, id, now \\ DateTime.utc_now()),
    do: delete_one(poll, id, now, "deleted", fn _settings -> :ok end)

  defp delete_one(poll, id, now, log, also) do
    with_settings(poll, "FOR SHARE", fn poll, settings ->
      case delete_stored(from(r in OpenResponse, where: r.poll_id == ^poll.id and r.id == ^id)) do
        0 ->
          {:error, :not_found}

        1 ->
          hide_totals(poll, settings, now)
          also.(settings)
          {:ok, :deleted}
      end
    end)
    |> case do
      {:ok, :deleted} ->
        Logger.info("Answer #{id} of the open poll #{poll.id} #{log}")
        :ok

      error ->
        error
    end
  rescue
    Ecto.Query.CastError -> {:error, :not_found}
  end

  @doc "Deletes all answers of a poll and returns their number."
  @spec delete_all_responses(Poll.t(), DateTime.t()) ::
          {:ok, non_neg_integer()} | {:error, atom()}
  def delete_all_responses(%Poll{} = poll, now \\ DateTime.utc_now()) do
    result =
      with_settings(poll, "FOR SHARE", fn poll, settings ->
        count = delete_stored(from(r in OpenResponse, where: r.poll_id == ^poll.id))
        if count > 0, do: hide_totals(poll, settings, now)
        {:ok, count}
      end)

    with {:ok, count} when count > 0 <- result,
         do: Logger.info("All #{count} answers of the open poll #{poll.id} deleted")

    result
  end

  # Deletes answers with everything that belongs to them, also the emails with
  # their rows in the send log. Runs in a transaction. The answers are locked
  # first, so that no email is written for them meanwhile.
  defp delete_stored(responses) do
    ids = from(r in responses, select: r.id, lock: "FOR UPDATE") |> Repo.all()
    OpenMailer.delete_messages(ids)
    {count, _} = Repo.delete_all(from(r in OpenResponse, where: r.id in ^ids))
    count
  end

  # After the end the counts are fixed. A count that then changes would tell
  # what the deleted answer was. The clock is read again, because the poll may
  # have ended while the deletion waited for the lock.
  defp hide_totals(poll, settings, now) do
    now = latest([now, DateTime.utc_now()])

    if ended?(poll, now) and is_nil(settings.totals_hidden_at),
      do: settings |> change(totals_hidden_at: seconds(now)) |> Repo.update!()
  end

  @doc """
  Deletes the answers of all polls past their deletion date, in small steps, and
  before that the addresses and emails whose time is over. A poll that fails is
  logged and does not hold up the others.
  """
  @spec purge(DateTime.t()) :: :ok
  def purge(now \\ DateTime.utc_now()) do
    OpenMailer.clean_up(now)

    now
    |> due()
    |> where([s], is_nil(s.purged_at) or exists(responses_of_poll()))
    |> order_by([s], asc: s.id)
    |> select([s], s.poll_id)
    |> Repo.all()
    |> Enum.each(&purge_poll(&1, now))
  end

  defp purge_poll(poll_id, now) do
    responses = from(r in OpenResponse, where: r.poll_id == ^poll_id)

    # Waits for answers that are just being saved. The number is stored before
    # anything is deleted: if a run stops halfway, the next one keeps it, and one
    # below the minimum stays below it.
    {:ok, _} =
      with_settings(%Poll{id: poll_id}, "FOR UPDATE", fn _poll, settings ->
        count = Repo.aggregate(responses, :count)

        if count >= @min_final_count and is_nil(settings.final_count),
          do: settings |> change(final_count: count) |> Repo.update(),
          else: {:ok, settings}
      end)

    purge_batches(responses)

    from(s in OpenSettings, where: s.poll_id == ^poll_id)
    |> Repo.update_all(set: [purged_at: seconds(now)])
  rescue
    # Only the kind of error: its message could hold data of a person.
    error ->
      Logger.error(
        "Answers of the open poll #{poll_id} could not be deleted: #{inspect(error.__struct__)}"
      )
  end

  defp purge_batches(responses) do
    {:ok, count} =
      Repo.transaction(fn -> delete_stored(from(r in responses, limit: @purge_batch)) end)

    if count > 0, do: purge_batches(responses)
  end

  # ---------------------------------------------------------------------------

  # Runs `fun` with the poll and its settings, both locked in this order.
  defp with_settings(%Poll{id: id}, lock, fun) do
    locked_poll(id, lock, fn poll ->
      case lock_settings(poll) do
        nil -> {:error, :not_an_open_poll}
        settings -> fun.(poll, settings)
      end
    end)
  end

  defp locked_poll(id, lock, fun) do
    query = from(p in Poll, where: p.id == ^id)

    query =
      case lock do
        "FOR UPDATE" -> lock(query, "FOR UPDATE")
        "FOR SHARE" -> lock(query, "FOR SHARE")
      end

    Repo.transaction(fn ->
      with %Poll{} = poll <- Repo.one(query),
           {:ok, result} <- poll |> Repo.preload(:options) |> fun.() do
        result
      else
        nil -> Repo.rollback(:not_found)
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp ok({:ok, _}), do: :ok
  defp ok(error), do: error

  defp seconds(time), do: DateTime.truncate(time, :second)
end
