defmodule Keila.Themes.ThemeSettings do
  @moduledoc """
  Theme of one project (ADR 0004). Empty fields fall back to the instance
  values and then to the neutral defaults (see `Keila.Themes`).

  The logo is stored in the database and served through a dedicated route,
  never under a public upload URL. `logo_data` is only loaded when the logo
  is served.
  """
  use Keila.Schema, prefix: "nth"

  alias Keila.Themes
  alias Keila.Themes.Color

  @max_logo_size 500_000

  @doc "Maximum size of a logo in bytes."
  def max_logo_size, do: @max_logo_size

  schema "theme_settings" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)

    field(:name, :string)
    field(:accent_color, :string)
    field(:accent_dark_color, :string)
    field(:accent_text_color, :string)
    field(:heading_font, :string)
    field(:body_font, :string)
    field(:logo_data, :binary, load_in_query: false)
    field(:logo_content_type, :string)

    timestamps()
  end

  @fields [
    :name,
    :accent_color,
    :accent_dark_color,
    :accent_text_color,
    :heading_font,
    :body_font
  ]

  @spec changeset(t(), map()) :: Ecto.Changeset.t(t())
  def changeset(struct, params) do
    struct
    |> cast(params, @fields)
    |> update_change(:name, &blank_to_nil/1)
    |> validate_length(:name, max: 60)
    |> normalize_colors()
    |> validate_colors()
    |> validate_inclusion(:heading_font, Themes.font_keys())
    |> validate_inclusion(:body_font, Themes.font_keys())
  end

  @spec logo_changeset(t(), binary(), String.t()) :: Ecto.Changeset.t(t())
  def logo_changeset(struct, data, content_type) do
    struct
    |> change(logo_data: data, logo_content_type: content_type)
    |> validate_inclusion(:logo_content_type, ["image/png", "image/svg+xml"])
  end

  @spec remove_logo_changeset(t()) :: Ecto.Changeset.t(t())
  def remove_logo_changeset(struct) do
    # `logo_data` is not loaded, so the change must be forced.
    struct
    |> change(logo_content_type: nil)
    |> force_change(:logo_data, nil)
  end

  defp normalize_colors(changeset) do
    Enum.reduce([:accent_color, :accent_dark_color, :accent_text_color], changeset, fn field,
                                                                                       acc ->
      update_change(acc, field, fn
        value when is_binary(value) ->
          value |> String.trim() |> String.downcase() |> blank_to_nil()

        value ->
          value
      end)
    end)
  end

  defp validate_colors(changeset) do
    [:accent_color, :accent_dark_color, :accent_text_color]
    |> Enum.reduce(changeset, fn field, acc ->
      validate_change(acc, field, fn ^field, value ->
        if Color.valid?(value), do: [], else: [{field, "must be a colour like #1a2b3c"}]
      end)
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
