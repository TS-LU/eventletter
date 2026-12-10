defmodule Keila.Events.EventType do
  @moduledoc """
  Reusable defaults for events of one kind, for example "Monthly meeting".

  The settings are copied into an event when it is created. Later changes to
  the type do not affect existing events.
  """
  use Keila.Schema, prefix: "evt"

  alias Keila.Events.Event

  schema "events_types" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:sender, Keila.Mailings.Sender, type: Keila.Mailings.Sender.Id)
    belongs_to(:template, Keila.Templates.Template, type: Keila.Templates.Template.Id)

    field(:name, :string)
    field(:reply_mode, Ecto.Enum, values: Event.reply_modes(), default: :opt_in)
    field(:allow_maybe, :boolean, default: false)
    field(:reply_deadline_hours, :integer)
    field(:language, :string)
    field(:signatur, :string)

    timestamps()
  end

  @fields [
    :name,
    :reply_mode,
    :allow_maybe,
    :reply_deadline_hours,
    :language,
    :sender_id,
    :template_id,
    :signatur
  ]

  @spec changeset(t(), map()) :: Ecto.Changeset.t(t())
  def changeset(struct \\ %__MODULE__{}, params) do
    struct
    |> cast(params, [:project_id | @fields])
    |> validate_required([:project_id, :name, :reply_mode])
    |> validate_length(:name, max: 255)
    |> validate_number(:reply_deadline_hours, greater_than_or_equal_to: 0)
    |> validate_signatur()
    |> validate_assoc_project(:sender, Keila.Mailings.Sender)
    |> validate_assoc_project(:template, Keila.Templates.Template)
  end

  @spec update_changeset(t(), map()) :: Ecto.Changeset.t(t())
  def update_changeset(struct, params) do
    struct
    |> cast(params, @fields)
    |> validate_required([:name, :reply_mode])
    |> validate_length(:name, max: 255)
    |> validate_number(:reply_deadline_hours, greater_than_or_equal_to: 0)
    |> validate_signatur()
    |> validate_assoc_project(:sender, Keila.Mailings.Sender)
    |> validate_assoc_project(:template, Keila.Templates.Template)
  end

  @doc """
  Validates `signatur`: a short key (letters, digits, `-` and `_`) that is
  passed to the email template as `{{ signatur }}`, so the template can
  choose whose signature to show. Empty means no signature.
  """
  @spec validate_signatur(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def validate_signatur(changeset) do
    changeset
    |> update_change(:signatur, &normalize_signatur/1)
    |> validate_length(:signatur, max: 32)
    |> validate_format(:signatur, ~r/^[a-z0-9_-]+$/,
      message: "may only contain lowercase letters, digits, - and _"
    )
  end

  defp normalize_signatur(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "" -> nil
      value -> value
    end
  end

  defp normalize_signatur(value), do: value
end
