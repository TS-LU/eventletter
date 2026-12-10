defmodule Keila.Events.Series do
  @moduledoc """
  A recurring event (ADR 0006).

  The series takes its content (title, place, local start time, duration,
  time zone, deadlines, reminders and invitees) from its source event, which
  is usually the first occurrence. The rule (`frequency`, `interval`,
  `weekday_ordinal`) is applied from `first_date` on; the series ends at
  `until` or after `count` occurrences. Occurrences are created as drafts up
  to `horizon_days` ahead. Dates in `skipped_dates` are never created again.
  """
  use Keila.Schema, prefix: "evs"

  @frequencies Enum.with_index([:weekly, :monthly_day, :monthly_weekday, :yearly])

  @doc false
  def frequencies, do: Keyword.keys(@frequencies)

  schema "events_series" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:source_event, Keila.Events.Event, type: Keila.Events.Event.Id)

    field(:frequency, Ecto.Enum, values: @frequencies)
    field(:interval, :integer, default: 1)
    field(:weekday_ordinal, :integer)
    field(:first_date, :date)
    field(:until, :date)
    field(:count, :integer)
    field(:horizon_days, :integer, default: 90)
    field(:skipped_dates, {:array, :date}, default: [])

    has_many(:events, Keila.Events.Event)

    timestamps()
  end

  @rule_fields [:frequency, :interval, :weekday_ordinal, :until, :count, :horizon_days]

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:project_id, :source_event_id, :first_date | @rule_fields])
    |> validate_required([:project_id, :source_event_id, :first_date])
    |> validate_rule()
  end

  @spec rule_changeset(t(), map()) :: Ecto.Changeset.t(t())
  def rule_changeset(%__MODULE__{} = series, params) do
    series
    |> cast(params, @rule_fields)
    |> validate_rule()
  end

  defp validate_rule(changeset) do
    changeset
    |> validate_required([:frequency, :interval, :horizon_days])
    |> validate_number(:interval, greater_than_or_equal_to: 1, less_than_or_equal_to: 52)
    |> validate_number(:horizon_days, greater_than_or_equal_to: 7, less_than_or_equal_to: 366)
    |> validate_number(:count, greater_than_or_equal_to: 1, less_than_or_equal_to: 500)
    |> validate_weekday_ordinal()
    |> validate_until()
  end

  defp validate_weekday_ordinal(changeset) do
    case get_field(changeset, :frequency) do
      :monthly_weekday ->
        changeset
        |> validate_required([:weekday_ordinal])
        |> validate_inclusion(:weekday_ordinal, [1, 2, 3, 4, -1])

      _ ->
        put_change(changeset, :weekday_ordinal, nil)
    end
  end

  defp validate_until(changeset) do
    first = get_field(changeset, :first_date)
    until = get_field(changeset, :until)

    if first && until && Date.compare(until, first) == :lt do
      add_error(changeset, :until, "must not be before the first date")
    else
      changeset
    end
  end
end
