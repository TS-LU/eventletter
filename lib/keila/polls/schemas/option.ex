defmodule Keila.Polls.Option do
  @moduledoc """
  One option of a poll: a date (a start time with an optional end time, or a
  whole day), a text (`label`), or both for a shift of a helper list.
  `capacity` limits how many people can take it. Times are stored in UTC; the
  poll's time zone is used for display.
  """
  use Keila.Schema, prefix: "plo"

  schema "poll_options" do
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)

    field(:starts_at, :utc_datetime)
    field(:ends_at, :utc_datetime)
    field(:all_day, :boolean, default: false)
    field(:position, :integer, default: 0)
    field(:label, :string)
    field(:capacity, :integer)

    timestamps()
  end

  @doc false
  def changeset(struct, params, position, kind) do
    struct
    |> cast(params, fields(kind))
    |> put_change(:position, position)
    |> validate_required(required(kind))
    |> validate_length(:label, max: 255)
    |> validate_number(:capacity, greater_than: 0, less_than_or_equal_to: 10_000)
    |> validate_ends_after_start()
  end

  defp fields(:date), do: [:starts_at, :ends_at, :all_day]
  defp fields(:choice), do: [:label, :capacity]
  defp fields(:helpers), do: [:label, :starts_at, :ends_at, :all_day, :capacity]

  defp required(:date), do: [:starts_at]
  defp required(:choice), do: [:label]
  defp required(:helpers), do: [:label, :starts_at, :capacity]

  @doc """
  Refuses a change of the time or text of an option that already has answers.
  The error has the validation `:answered`.
  """
  def validate_time_kept(changeset, answered_option_ids) do
    answered? =
      not is_nil(changeset.data.id) and MapSet.member?(answered_option_ids, changeset.data.id)

    if answered? and
         Enum.any?([:label, :starts_at, :ends_at, :all_day], &Map.has_key?(changeset.changes, &1)) do
      add_error(changeset, :starts_at, "cannot be changed after answers were given",
        validation: :answered
      )
    else
      changeset
    end
  end

  @doc """
  Refuses a limit below the number of people who already have a place.
  `taken` maps option ids to that number. The error has the validation
  `:below_taken`.
  """
  def validate_places_kept(changeset, taken) do
    capacity = Map.get(changeset.changes, :capacity)

    if capacity && changeset.data.id && capacity < Map.get(taken, changeset.data.id, 0) do
      add_error(changeset, :capacity, "is below the number of sign-ups", validation: :below_taken)
    else
      changeset
    end
  end

  defp validate_ends_after_start(changeset) do
    starts_at = get_field(changeset, :starts_at)
    ends_at = get_field(changeset, :ends_at)

    if starts_at && ends_at && DateTime.compare(ends_at, starts_at) == :lt do
      add_error(changeset, :ends_at, "must be after the start")
    else
      changeset
    end
  end
end
