defmodule Keila.Events.AuditEntry do
  @moduledoc """
  Records who changed which reply or event state, and when.
  Contains no message content.
  """
  use Keila.Schema, prefix: "eva"

  @actor_types Enum.with_index([:user, :participant, :system])

  schema "events_audit_entries" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)
    belongs_to(:participant, Keila.Events.Participant, type: Keila.Events.Participant.Id)

    field(:actor_type, Ecto.Enum, values: @actor_types)
    field(:actor_id, :string)
    field(:action, :string)
    field(:old_state, :string)
    field(:new_state, :string)

    timestamps(updated_at: false)
  end

  @spec changeset(map()) :: Ecto.Changeset.t(t())
  def changeset(params) do
    %__MODULE__{}
    |> cast(params, [
      :project_id,
      :event_id,
      :participant_id,
      :actor_type,
      :actor_id,
      :action,
      :old_state,
      :new_state
    ])
    |> validate_required([:project_id, :event_id, :actor_type, :action])
  end
end
