defmodule Keila.Polls.HistoryEntry do
  @moduledoc """
  One change organisers made to a poll (Eventletter, see `Keila.Polls.History`).
  """
  use Keila.Schema, prefix: "plh"

  schema "poll_history_entries" do
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:action, :string)
    field(:details, :map, default: %{})

    timestamps(updated_at: false)
  end
end
