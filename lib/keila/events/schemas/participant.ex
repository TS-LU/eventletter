defmodule Keila.Events.Participant do
  @moduledoc """
  One invited contact (or, later, a registered guest) of an event.

  `state` is the reply. Delivery and attendance are stored separately.
  `link_version` is part of the personal reply link; increasing it revokes
  all links issued before.
  """
  use Keila.Schema, prefix: "evp"

  @states Enum.with_index([
            :pending,
            :planned,
            :accepted,
            :declined,
            :maybe,
            :waitlisted,
            :cancelled_by_organiser
          ])
  @replied_by Enum.with_index([:self, :organiser, :system])
  @attendance Enum.with_index([:present, :absent, :excused])

  @doc false
  def states, do: Keyword.keys(@states)

  schema "events_participants" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)
    belongs_to(:contact, Keila.Contacts.Contact, type: Keila.Contacts.Contact.Id)

    field(:state, Ecto.Enum, values: @states)
    field(:guest_count, :integer, default: 0)
    # Answers to the questions of the event, see `Keila.Events.Answers`
    field(:answers, :map)
    field(:guest_names, {:array, :string})
    field(:waitlisted_at, :utc_datetime_usec)
    field(:replied_at, :utc_datetime)
    field(:replied_by, Ecto.Enum, values: @replied_by)
    field(:attendance, Ecto.Enum, values: @attendance)
    field(:link_version, :integer, default: 1)
    field(:delivery_failed_at, :utc_datetime)
    field(:delivery_failed_by, :string)
    # Explicit consent to special categories of data (Art. 9 GDPR, ADR 0032).
    field(:art9_consent_at, :utc_datetime)
    field(:consent_version, :string)
    field(:consent_withdrawn_at, :utc_datetime)

    timestamps()
  end

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:project_id, :event_id, :contact_id, :state])
    |> validate_required([:project_id, :event_id, :contact_id, :state])
    |> unique_constraint([:event_id, :contact_id])
  end

  @doc false
  def attendance_values, do: Keyword.keys(@attendance)

  @spec attendance_changeset(t(), atom() | nil) :: Ecto.Changeset.t(t())
  def attendance_changeset(struct, attendance), do: change(struct, attendance: attendance)

  @spec reply_changeset(t(), atom(), atom()) :: Ecto.Changeset.t(t())
  def reply_changeset(struct, state, replied_by) do
    change(struct,
      state: state,
      replied_by: replied_by,
      replied_at: DateTime.utc_now() |> DateTime.truncate(:second)
    )
  end
end
