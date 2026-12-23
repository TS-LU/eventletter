defmodule Keila.Polls.OpenVote do
  @moduledoc "The answer to one date in an `Keila.Polls.OpenResponse`."
  use Keila.Schema, prefix: "pov"

  schema "poll_open_votes" do
    belongs_to(:response, Keila.Polls.OpenResponse, type: Keila.Polls.OpenResponse.Id)
    belongs_to(:option, Keila.Polls.Option, type: Keila.Polls.Option.Id)

    field(:answer, Ecto.Enum, values: Enum.with_index(Keila.Polls.Vote.answers()))
  end
end
