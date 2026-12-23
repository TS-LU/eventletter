defmodule Keila.Polls.OpenSend do
  @moduledoc """
  One email to a person who answered an open date poll, for the sending limits
  of `Keila.Polls.OpenMailer`. Holds a keyed hash of the address and is deleted
  within a day.
  """
  use Keila.Schema, prefix: "poe"

  schema "poll_open_sends" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)

    field(:email_hash, :binary, redact: true)
    field(:inserted_at, :utc_datetime)
  end
end
