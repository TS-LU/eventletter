defmodule Keila.Polls.Poll do
  @moduledoc """
  A poll (ADR 0007, ADR 0029): the organiser proposes up to 20 options and
  invited people answer them. The `kind` says what the options are:

    * `:date` - dates; people answer yes, maybe or no for each one. Without
      `allow_maybe` they answer yes or no
    * `:vote` - yes, no and abstain; people choose one
    * `:choice` - texts; people choose one or several (`max_choices`)
    * `:helpers` - tasks or shifts with a time and a number of places; people
      sign up for them

  States: `draft` (being prepared), `open` (answers accepted until
  `closes_at`), `closed` (optionally with a chosen option) and `archived`.
  In an `anonymous` poll, answers are stored without a link to the person.
  With `notify_organizers`, the responsible members of the project get an
  email about new answers (see `Keila.Polls.OrganizerNotice`).
  """
  use Keila.Schema, prefix: "pll"

  @states Enum.with_index([:draft, :open, :closed, :archived])
  @max_options 20
  @kinds Enum.with_index([:date, :vote, :choice, :helpers])
  @vote_options ["yes", "no", "abstain"]

  @doc "The kinds of polls."
  def kinds, do: Keyword.keys(@kinds)

  @doc "The fixed options of a vote, stored as their `label`."
  def vote_options, do: @vote_options

  @doc """
  The answers of a poll for its totals and exports. Only a date poll can be
  without `maybe`.
  """
  @spec answers(t()) :: [atom()]
  def answers(%__MODULE__{kind: :date, allow_maybe: false}), do: [:yes, :no]
  def answers(%__MODULE__{}), do: Keila.Polls.Vote.answers()

  @doc "Maximum number of options of a poll."
  def max_options, do: @max_options

  schema "polls" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:sender, Keila.Mailings.Sender, type: Keila.Mailings.Sender.Id)
    belongs_to(:template, Keila.Templates.Template, type: Keila.Templates.Template.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)
    belongs_to(:chosen_option, Keila.Polls.Option, type: Keila.Polls.Option.Id)

    field(:kind, Ecto.Enum, values: @kinds, default: :date)
    field(:max_choices, :integer)
    field(:results_hidden, :boolean, default: false)
    field(:title, :string)
    field(:description, :string)
    field(:location, :string)
    field(:online_meeting_url, :string)
    field(:time_zone, :string, default: "Europe/Luxembourg")
    field(:language, :string)
    field(:signatur, :string)

    field(:state, Ecto.Enum, values: @states, default: :draft)
    field(:closes_at, :utc_datetime)
    field(:anonymous, :boolean, default: false)
    field(:show_names, :boolean, default: false)
    field(:reminders_enabled, :boolean, default: true)
    field(:allow_remarks, :boolean, default: false)
    field(:allow_maybe, :boolean, default: true)
    field(:notify_organizers, :boolean, default: false)
    field(:organizers_notified_at, :utc_datetime)
    field(:opened_at, :utc_datetime)
    field(:closed_at, :utc_datetime)
    # What stays when the answers are deleted, see `Keila.Polls.Retention`
    field(:answers_deleted_at, :utc_datetime)
    field(:final_counts, :map)

    has_many(:options, Keila.Polls.Option, on_replace: :delete, preload_order: [asc: :position])
    has_many(:participants, Keila.Polls.Participant)

    timestamps()
  end

  @fields [
    :title,
    :description,
    :location,
    :online_meeting_url,
    :time_zone,
    :language,
    :signatur,
    :closes_at,
    :show_names,
    :reminders_enabled,
    :allow_remarks,
    :notify_organizers,
    :max_choices,
    :results_hidden,
    :sender_id,
    :template_id
  ]

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    changeset =
      cast(%__MODULE__{}, params, [:project_id, :anonymous, :kind | @fields])

    kind = get_field(changeset, :kind)

    changeset
    |> validate_required([:project_id, :kind])
    |> named_helpers(kind)
    |> cast_maybe(params, kind)
    |> put_options(params, kind)
    |> cast_event(params, kind)
    |> validate_common()
    |> validate_anonymous_limits()
  end

  @doc """
  Changeset for edits by organisers. Anonymity can only be changed while the
  poll is a draft, because existing answers cannot be moved between modes.
  The time of an option in `answered_option_ids` cannot be changed: the
  answers were given for that time. Such an option can still be removed.
  `taken` maps option ids to the number of people with a place: a limit cannot
  go below it. In an anonymous poll no limit can be set or changed, only
  removed, and a choice with answers takes no new option.
  """
  @spec update_changeset(t(), map(), MapSet.t(), map()) :: Ecto.Changeset.t(t())
  def update_changeset(
        %__MODULE__{} = poll,
        params,
        answered_option_ids \\ MapSet.new(),
        taken \\ %{}
      ) do
    fields = if poll.state == :draft, do: [:anonymous | @fields], else: @fields

    poll
    |> cast(params, fields)
    |> named_helpers(poll.kind)
    |> cast_maybe(params, poll.kind)
    |> update_options(
      poll.kind,
      answered_option_ids,
      &Keila.Polls.Option.validate_places_kept(&1, taken)
    )
    |> cast_event(params, poll.kind)
    |> validate_common()
    |> validate_anonymous_limits()
    |> validate_options_added(answered_option_ids)
  end

  # A helper list is there to see who helps, so it is never anonymous.
  defp named_helpers(changeset, :helpers), do: put_change(changeset, :anonymous, false)
  defp named_helpers(changeset, _kind), do: changeset

  # The other kinds have no "maybe" that could be switched off.
  defp cast_maybe(changeset, params, :date) do
    changeset
    |> cast(params, [:allow_maybe])
    |> validate_required([:allow_maybe])
  end

  defp cast_maybe(changeset, _params, _kind), do: changeset

  # Only a helper list is linked to an event by hand. A date poll gets its
  # event when the event is created from it.
  defp cast_event(changeset, params, :helpers) do
    changeset
    |> cast(params, [:event_id])
    |> validate_assoc_project(:event, Keila.Events.Event)
  end

  defp cast_event(changeset, _params, _kind), do: changeset

  # A vote always has the same three options; they are not taken from the form.
  defp put_options(changeset, _params, :vote) do
    options =
      Enum.with_index(@vote_options, fn label, position ->
        %Keila.Polls.Option{}
        |> change(label: label, position: position)
      end)

    put_assoc(changeset, :options, options)
  end

  defp put_options(changeset, _params, kind) do
    cast_assoc(changeset, :options,
      with: fn option, params, position ->
        Keila.Polls.Option.changeset(option, params, position, kind)
      end
    )
  end

  defp update_options(changeset, :vote, _answered_option_ids, _check_places), do: changeset

  defp update_options(changeset, kind, answered_option_ids, check_places) do
    cast_assoc(changeset, :options,
      with: fn option, params, position ->
        option
        |> Keila.Polls.Option.changeset(params, position, kind)
        |> Keila.Polls.Option.validate_time_kept(answered_option_ids)
        |> check_places.()
      end
    )
  end

  @spec state_changeset(t(), map()) :: Ecto.Changeset.t(t())
  def state_changeset(%__MODULE__{} = poll, changes), do: change(poll, changes)

  defp validate_common(changeset) do
    changeset
    |> validate_required([:title, :time_zone])
    |> validate_length(:title, max: 255)
    |> validate_length(:description, max: 20_000)
    |> validate_length(:location, max: 255)
    |> Keila.Events.OnlineMeeting.validate()
    |> validate_inclusion(:language, Keila.Events.Emails.languages())
    |> validate_time_zone()
    |> validate_options()
    |> validate_number(:max_choices, greater_than: 0, less_than_or_equal_to: @max_options)
    |> Keila.Events.EventType.validate_signatur()
    |> validate_assoc_project(:sender, Keila.Mailings.Sender)
    |> validate_assoc_project(:template, Keila.Templates.Template)
  end

  # "Full" tells at once what a person chose, whatever the limit is. An
  # anonymous poll therefore takes no limit; one from an earlier version stays
  # as it is until it is removed. The error has the validation
  # `:anonymous_limit`.
  defp validate_anonymous_limits(changeset) do
    switched_on? = is_nil(changeset.data.id) or Map.has_key?(changeset.changes, :anonymous)

    limited? =
      get_field(changeset, :anonymous) == true and
        Enum.any?(kept_options(changeset), fn option ->
          not is_nil(get_field(option, :capacity)) and
            (switched_on? or Map.has_key?(option.changes, :capacity))
        end)

    if limited?,
      do: add_error(changeset, :options, "cannot be limited", validation: :anonymous_limit),
      else: changeset
  end

  # In an anonymous choice the counts add up to the number of people, so a new
  # option would hide the whole result unless enough people answered again. The
  # error has the validation `:anonymous_option`.
  defp validate_options_added(
         %{data: %{anonymous: true, kind: :choice}} = changeset,
         answered_option_ids
       ) do
    added? =
      MapSet.size(answered_option_ids) > 0 and
        Enum.any?(kept_options(changeset), &is_nil(&1.data.id))

    if added?,
      do: add_error(changeset, :options, "cannot be added", validation: :anonymous_option),
      else: changeset
  end

  defp validate_options_added(changeset, _answered_option_ids), do: changeset

  defp kept_options(changeset) do
    changeset
    |> get_assoc(:options, :changeset)
    |> Enum.reject(&(&1.action in [:replace, :delete]))
  end

  defp validate_time_zone(changeset) do
    validate_change(changeset, :time_zone, fn :time_zone, tz ->
      case DateTime.now(tz) do
        {:ok, _} -> []
        {:error, _} -> [time_zone: "is not a known time zone"]
      end
    end)
  end

  defp validate_options(changeset) do
    if length(kept_options(changeset)) > @max_options do
      add_error(changeset, :options, "can be at most %{count}", count: @max_options)
    else
      changeset
    end
  end
end
