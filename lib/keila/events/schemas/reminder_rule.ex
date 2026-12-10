defmodule Keila.Events.ReminderRule do
  @moduledoc """
  A reminder sent a number of hours before the event or before the reply
  deadline (ADR 0006).

  A rule belongs to an event type or to one event. The rules of a type are
  copied into each new event of that type; the copies can be switched off per
  event. `only_open` limits the reminder to participants who have not
  replied yet.
  """
  use Keila.Schema, prefix: "evr"

  @kinds Enum.with_index([:before_event, :before_deadline])

  @doc false
  def kinds, do: Keyword.keys(@kinds)

  schema "events_reminder_rules" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:type, Keila.Events.EventType, type: Keila.Events.EventType.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)

    field(:kind, Ecto.Enum, values: @kinds)
    field(:offset_hours, :integer)
    field(:only_open, :boolean, default: false)
    field(:enabled, :boolean, default: true)

    timestamps()
  end

  # At most one year before the event.
  @max_offset_hours 24 * 365

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:project_id, :type_id, :event_id, :kind, :offset_hours, :only_open])
    |> validate_required([:project_id, :kind, :offset_hours])
    |> validate_number(:offset_hours,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: @max_offset_hours
    )
    |> validate_assoc_project(:type, Keila.Events.EventType)
    |> validate_assoc_project(:event, Keila.Events.Event)
    |> check_constraint(:type_id, name: :events_reminder_rules_one_owner)
  end

  @spec enabled_changeset(t(), boolean()) :: Ecto.Changeset.t(t())
  def enabled_changeset(%__MODULE__{} = rule, enabled?), do: change(rule, enabled: enabled?)
end
