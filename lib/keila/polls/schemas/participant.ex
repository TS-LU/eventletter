defmodule Keila.Polls.Participant do
  @moduledoc """
  One invited contact of a poll. `link_version` is part of the personal
  link; increasing it revokes all links issued before. `answered_at` records
  that the person answered, also in anonymous polls.
  """
  use Keila.Schema, prefix: "plp"

  schema "poll_participants" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)
    belongs_to(:contact, Keila.Contacts.Contact, type: Keila.Contacts.Contact.Id)

    field(:link_version, :integer, default: 1)
    field(:invited_at, :utc_datetime)
    field(:answered_at, :utc_datetime)

    timestamps()
  end
end
