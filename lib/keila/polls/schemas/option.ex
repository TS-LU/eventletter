defmodule Keila.Polls.Option do
  @moduledoc """
  One proposed date of a poll: a start time, an optional end time, or a whole
  day. Times are stored in UTC; the poll's time zone is used for display.
  """
  use Keila.Schema, prefix: "plo"

  schema "poll_options" do
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)

    field(:starts_at, :utc_datetime)
    field(:ends_at, :utc_datetime)
    field(:all_day, :boolean, default: false)
    field(:position, :integer, default: 0)

    timestamps()
  end

  @doc false
  def changeset(struct, params, position) do
    struct
    |> cast(params, [:starts_at, :ends_at, :all_day])
    |> put_change(:position, position)
    |> validate_required([:starts_at])
    |> validate_ends_after_start()
  end

  @doc """
  Refuses a change of the time of an option that already has answers. The
  error has the validation `:answered`.
  """
  def validate_time_kept(changeset, answered_option_ids) do
    answered? =
      not is_nil(changeset.data.id) and MapSet.member?(answered_option_ids, changeset.data.id)

    if answered? and
         Enum.any?([:starts_at, :ends_at, :all_day], &Map.has_key?(changeset.changes, &1)) do
      add_error(changeset, :starts_at, "cannot be changed after answers were given",
        validation: :answered
      )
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
