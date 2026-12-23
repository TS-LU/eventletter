defmodule Keila.ContentTemplates.ContentTemplate do
  @moduledoc """
  A reusable text for campaigns or events (ADR 0010).

  The `payload` is a snapshot of the content: for a campaign the subject,
  preview text, body in the form of its editor, layout, sender, segment and
  settings. It holds no dates, no send state and no recipients.
  """
  use Keila.Schema, prefix: "ct"

  @kinds [:campaign, :event]

  schema "content_templates" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    field(:kind, Ecto.Enum, values: @kinds)
    field(:name, :string)
    field(:description, :string)
    field(:payload, :map, default: %{})

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(struct \\ %__MODULE__{}, params) do
    struct
    |> cast(params, [:project_id, :kind, :name, :description, :payload])
    |> update_change(:name, &trim/1)
    |> update_change(:description, &trim/1)
    |> validate_required([:project_id, :kind, :name])
    |> validate_length(:name, max: 255)
    |> validate_length(:description, max: 2_000)
    |> validate_online_meeting()
  end

  @doc false
  def update_changeset(struct, params) do
    struct
    |> cast(params, [:name, :description, :payload])
    |> update_change(:name, &trim/1)
    |> update_change(:description, &trim/1)
    |> validate_required([:name])
    |> validate_length(:name, max: 255)
    |> validate_length(:description, max: 2_000)
    |> validate_online_meeting()
  end

  # The link to an online meeting in an event template is checked when the
  # template is saved, not only when an event is created from it.
  defp validate_online_meeting(changeset) do
    with :event <- get_field(changeset, :kind),
         %{} = payload <- get_change(changeset, :payload) do
      {%{}, %{online_meeting_url: :string}}
      |> cast(payload, [:online_meeting_url])
      |> Keila.Events.OnlineMeeting.validate()
      |> Map.fetch!(:errors)
      |> Enum.reduce(changeset, fn {field, {message, opts}}, changeset ->
        add_error(changeset, field, message, opts)
      end)
    else
      _ -> changeset
    end
  end

  defp trim(nil), do: nil
  defp trim(value), do: String.trim(value)
end
