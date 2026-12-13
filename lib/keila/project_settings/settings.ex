defmodule Keila.ProjectSettings.Settings do
  @moduledoc """
  Settings of one project (ADR 0019). An empty field means "use the default",
  so the table needs no change when a project is created.
  """
  use Keila.Schema, prefix: "nps"

  @languages ~w(de en fr lb)

  @doc "Languages a project can write its texts in."
  @spec languages() :: [String.t()]
  def languages, do: @languages

  schema "project_settings" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)

    field(:language, :string)
    field(:signature, :string)
    field(:footer_text, :string)

    belongs_to(:default_sender, Keila.Mailings.Sender, type: Keila.Mailings.Sender.Id)
    belongs_to(:default_template, Keila.Templates.Template, type: Keila.Templates.Template.Id)
    field(:time_zone, :string)
    field(:appointment_language, :string)
    field(:export_level, :string)
    field(:trash_days, :integer)

    timestamps()
  end

  @spec changeset(t(), map()) :: Ecto.Changeset.t(t())
  def changeset(struct, params) do
    struct
    |> cast(params, [
      :language,
      :signature,
      :footer_text,
      :default_sender_id,
      :default_template_id,
      :time_zone,
      :appointment_language,
      :export_level,
      :trash_days
    ])
    |> update_change(:language, &blank_to_nil/1)
    |> update_change(:signature, &blank_to_nil/1)
    |> update_change(:footer_text, &blank_to_nil/1)
    |> update_change(:time_zone, &blank_to_nil/1)
    |> update_change(:appointment_language, &blank_to_nil/1)
    |> validate_inclusion(:language, @languages)
    |> validate_inclusion(:appointment_language, @languages)
    |> validate_time_zone()
    |> update_change(:export_level, &blank_to_nil/1)
    |> validate_export_level()
    |> validate_number(:trash_days,
      greater_than_or_equal_to: 1,
      less_than_or_equal_to: Keila.Trash.instance_days()
    )
    |> validate_length(:signature, max: 1000)
    |> validate_length(:footer_text, max: 200)
  end

  defp validate_time_zone(changeset) do
    validate_change(changeset, :time_zone, fn :time_zone, zone ->
      case DateTime.now(zone) do
        {:ok, _} -> []
        {:error, _} -> [time_zone: "is not a known time zone"]
      end
    end)
  end

  # A project can be stricter than the instance, never looser (ADR 0025).
  defp validate_export_level(changeset) do
    instance = Keila.Exports.instance_level()

    validate_change(changeset, :export_level, fn :export_level, level ->
      allowed =
        for l <- Keila.Exports.levels(),
            not Keila.Exports.looser?(l, instance),
            do: to_string(l)

      if level in allowed, do: [], else: [export_level: "is not allowed on this instance"]
    end)
  end

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(value), do: value
end
