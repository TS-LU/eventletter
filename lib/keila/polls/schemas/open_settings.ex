defmodule Keila.Polls.OpenSettings do
  @moduledoc """
  What an open date poll has in addition to other polls: a poll is
  open to everybody with the link when it has this row, and only then.
  See `Keila.Polls.Open`.
  """
  use Keila.Schema, prefix: "pos"

  @sensitive_answers Enum.with_index([:no, :yes, :unsure])
  # Keeping answers longer than this needs a written reason
  @days_without_reason 30
  @max_days 90
  @max_responses 1_000

  schema "poll_open_settings" do
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)
    belongs_to(:sensitive_answered_by, Keila.Auth.User, type: Keila.Auth.User.Id)

    field(:public_key, :string)
    field(:show_totals, :boolean, default: false)
    field(:retention_days, :integer, default: 30)
    field(:retention_reason, :string)
    field(:sensitive_answer, Ecto.Enum, values: @sensitive_answers)
    field(:sensitive_answered_at, :utc_datetime)
    field(:max_responses, :integer, default: 100)
    field(:first_response_at, :utc_datetime)
    field(:totals_hidden_at, :utc_datetime)
    field(:reported_count, :integer, default: 0)
    field(:final_count, :integer)
    field(:purged_at, :utc_datetime)

    timestamps()
  end

  @doc "The answers to the question whether a poll touches sensitive data."
  def sensitive_answers, do: Keyword.keys(@sensitive_answers)

  @doc "A random key for the public link."
  @spec new_public_key() :: String.t()
  def new_public_key, do: :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)

  @doc """
  Changeset for organisers. The people who answered were told how long their
  answer is kept and whether others see counts. From the first answer on, the
  time can therefore only be shortened and the counts only be switched off,
  also when that answer has been deleted since.
  """
  @spec changeset(t(), map()) :: Ecto.Changeset.t(t())
  def changeset(%__MODULE__{} = settings, params) do
    settings
    |> cast(params, [:show_totals, :retention_days, :retention_reason, :max_responses])
    |> update_change(:retention_reason, &(&1 && String.trim(&1)))
    |> validate_required([:show_totals, :retention_days, :max_responses])
    |> validate_number(:retention_days,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: @max_days
    )
    |> validate_number(:max_responses,
      greater_than: 0,
      less_than_or_equal_to: @max_responses
    )
    |> validate_length(:retention_reason, max: 1_000)
    |> validate_reason()
    |> validate_promises_kept()
  end

  defp validate_reason(changeset) do
    if (get_field(changeset, :retention_days) || 0) > @days_without_reason,
      do: validate_required(changeset, [:retention_reason]),
      else: put_change(changeset, :retention_reason, nil)
  end

  defp validate_promises_kept(%{data: %{first_response_at: nil}} = changeset), do: changeset

  defp validate_promises_kept(%{data: %{retention_days: days}} = changeset) do
    changeset
    |> validate_change(:retention_days, fn :retention_days, new ->
      if new > days,
        do: [retention_days: {"can only be shortened", validation: :answered}],
        else: []
    end)
    |> validate_change(:show_totals, fn :show_totals, on? ->
      if on?,
        do: [show_totals: {"cannot be switched on", validation: :answered}],
        else: []
    end)
  end
end
