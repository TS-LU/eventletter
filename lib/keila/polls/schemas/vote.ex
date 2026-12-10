defmodule Keila.Polls.Vote do
  @moduledoc """
  The answer of one person to one option: `yes`, `maybe` or `no`. A missing
  row means the option was not answered.

  In anonymous polls `participant_id` is empty and `ballot_key` identifies
  the ballot instead (see `Keila.Polls`).
  """
  use Keila.Schema, prefix: "plv"

  @answers Enum.with_index([:yes, :maybe, :no])

  @doc "Possible answers."
  def answers, do: Keyword.keys(@answers)

  schema "poll_votes" do
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)
    belongs_to(:option, Keila.Polls.Option, type: Keila.Polls.Option.Id)
    belongs_to(:participant, Keila.Polls.Participant, type: Keila.Polls.Participant.Id)

    field(:ballot_key, :string)
    field(:answer, Ecto.Enum, values: @answers)

    timestamps()
  end
end
