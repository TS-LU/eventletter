defmodule Keila.Polls.Participant do
  @moduledoc """
  One invited contact of a poll. `link_version` is part of the personal
  link; increasing it revokes all links issued before. `answered_at` records
  that the person answered, also in anonymous polls. `entered_by_organiser`
  marks answers that an organiser entered for the person (ADR 0011), and
  `remark` holds the optional short remark of the person. `notice_pending`
  marks an answer that the organisers have not been told about yet (see
  `Keila.Polls.OrganizerNotice`).
  """
  use Keila.Schema, prefix: "plp"

  schema "poll_participants" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:poll, Keila.Polls.Poll, type: Keila.Polls.Poll.Id)
    belongs_to(:contact, Keila.Contacts.Contact, type: Keila.Contacts.Contact.Id)

    field(:link_version, :integer, default: 1)
    field(:delivery_failed_at, :utc_datetime)
    field(:delivery_failed_by, :string)
    field(:invited_at, :utc_datetime)
    field(:answered_at, :utc_datetime)
    field(:entered_by_organiser, :boolean, default: false)
    field(:remark, :string)
    field(:notice_pending, :boolean, default: false)

    timestamps()
  end
end
