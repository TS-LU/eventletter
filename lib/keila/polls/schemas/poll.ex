defmodule Keila.Polls.Poll do
  @moduledoc """
  A date poll (ADR 0007): the organiser proposes up to 20 dates, invited
  people answer yes, maybe or no for each one.

  States: `draft` (being prepared), `open` (answers accepted until
  `closes_at`), `closed` (optionally with a chosen option) and `archived`.
  In an `anonymous` poll, answers are stored without a link to the person.
  """
  use Keila.Schema, prefix: "pll"

  @states Enum.with_index([:draft, :open, :closed, :archived])
  @max_options 20

  @doc "Maximum number of options of a poll."
  def max_options, do: @max_options

  schema "polls" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:sender, Keila.Mailings.Sender, type: Keila.Mailings.Sender.Id)
    belongs_to(:template, Keila.Templates.Template, type: Keila.Templates.Template.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)
    belongs_to(:chosen_option, Keila.Polls.Option, type: Keila.Polls.Option.Id)

    field(:title, :string)
    field(:description, :string)
    field(:location, :string)
    field(:time_zone, :string, default: "Europe/Luxembourg")
    field(:language, :string)
    field(:signatur, :string)

    field(:state, Ecto.Enum, values: @states, default: :draft)
    field(:closes_at, :utc_datetime)
    field(:anonymous, :boolean, default: false)
    field(:show_names, :boolean, default: false)
    field(:reminders_enabled, :boolean, default: true)
    field(:allow_remarks, :boolean, default: false)
    field(:opened_at, :utc_datetime)
    field(:closed_at, :utc_datetime)

    has_many(:options, Keila.Polls.Option, on_replace: :delete, preload_order: [asc: :position])
    has_many(:participants, Keila.Polls.Participant)

    timestamps()
  end

  @fields [
    :title,
    :description,
    :location,
    :time_zone,
    :language,
    :signatur,
    :closes_at,
    :show_names,
    :reminders_enabled,
    :allow_remarks,
    :sender_id,
    :template_id
  ]

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:project_id, :anonymous | @fields])
    |> validate_required([:project_id])
    |> cast_assoc(:options, with: &Keila.Polls.Option.changeset/3)
    |> validate_common()
  end

  @doc """
  Changeset for edits by organisers. Anonymity can only be changed while the
  poll is a draft, because existing answers cannot be moved between modes.
  The time of an option in `answered_option_ids` cannot be changed: the
  answers were given for that time. Such an option can still be removed.
  """
  @spec update_changeset(t(), map(), MapSet.t()) :: Ecto.Changeset.t(t())
  def update_changeset(%__MODULE__{} = poll, params, answered_option_ids \\ MapSet.new()) do
    fields = if poll.state == :draft, do: [:anonymous | @fields], else: @fields

    poll
    |> cast(params, fields)
    |> cast_assoc(:options,
      with: fn option, params, position ->
        option
        |> Keila.Polls.Option.changeset(params, position)
        |> Keila.Polls.Option.validate_time_kept(answered_option_ids)
      end
    )
    |> validate_common()
  end

  @spec state_changeset(t(), map()) :: Ecto.Changeset.t(t())
  def state_changeset(%__MODULE__{} = poll, changes), do: change(poll, changes)

  defp validate_common(changeset) do
    changeset
    |> validate_required([:title, :time_zone])
    |> validate_length(:title, max: 255)
    |> validate_length(:description, max: 20_000)
    |> validate_length(:location, max: 255)
    |> validate_inclusion(:language, Keila.Events.Emails.languages())
    |> validate_time_zone()
    |> validate_options()
    |> Keila.Events.EventType.validate_signatur()
    |> validate_assoc_project(:sender, Keila.Mailings.Sender)
    |> validate_assoc_project(:template, Keila.Templates.Template)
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
    options =
      changeset
      |> get_assoc(:options, :changeset)
      |> Enum.reject(&(&1.action in [:replace, :delete]))

    if length(options) > @max_options do
      add_error(changeset, :options, "can be at most %{count}", count: @max_options)
    else
      changeset
    end
  end
end
