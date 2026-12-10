defmodule Keila.Events.EventMessage do
  @moduledoc """
  A free message from the organisers to a group of participants of an event
  (ADR 0009, step 2), for example a new place, parking hints, the minutes or
  a thank-you. It is written as a draft, checked with a preview and a test
  email, and then sent once through the event outbox.
  """
  use Keila.Schema, prefix: "evm"

  @groups Enum.with_index([:accepted, :open, :not_declined, :declined])
  @states Enum.with_index([:draft, :sent])

  @doc "Groups a message can go to."
  def groups, do: Keyword.keys(@groups)

  schema "events_messages" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:event, Keila.Events.Event, type: Keila.Events.Event.Id)

    field(:group, Ecto.Enum, values: @groups)
    field(:subject, :string)
    field(:body, :string)
    field(:state, Ecto.Enum, values: @states, default: :draft)
    field(:sent_at, :utc_datetime)
    field(:sent_count, :integer)

    timestamps()
  end

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:project_id, :event_id, :group, :subject, :body])
    |> validate_required([:project_id, :event_id])
    |> validate_content()
    |> validate_assoc_project(:event, Keila.Events.Event)
  end

  @spec update_changeset(t(), map()) :: Ecto.Changeset.t(t())
  def update_changeset(%__MODULE__{} = message, params) do
    message
    |> cast(params, [:group, :subject, :body])
    |> validate_content()
  end

  defp validate_content(changeset) do
    changeset
    |> validate_required([:group, :subject, :body])
    |> validate_length(:subject, max: 200)
    |> validate_length(:body, max: 20_000)
  end
end
