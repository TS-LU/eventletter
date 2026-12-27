defmodule Keila.Events.Question do
  @moduledoc """
  One of the questions an event asks with the reply (ADR 0044): a short text,
  a choice of one option, or yes/no. All of them are optional.
  """
  use Ecto.Schema
  import Ecto.Changeset
  use Gettext, backend: KeilaWeb.Gettext.Backend

  @kinds [:text, :choice, :yes_no]
  @max_options 10
  @max_label 200
  @max_option 100
  @health_purposes [:catering, :access]

  @primary_key {:id, :binary_id, autogenerate: true}
  embedded_schema do
    field(:label, :string)
    field(:kind, Ecto.Enum, values: @kinds, default: :text)
    field(:options, {:array, :string}, default: [])
    # Set for a question about health; it needs an explicit consent.
    field(:health_purpose, Ecto.Enum, values: @health_purposes)
    # The options as typed in the form, one per line.
    field(:options_text, :string, virtual: true)
  end

  def kinds, do: @kinds
  def max_options, do: @max_options
  def health_purposes, do: @health_purposes

  @doc false
  def changeset(question, params) do
    question
    |> cast(params, [:id, :label, :kind, :options, :options_text, :health_purpose])
    |> update_change(:label, &(&1 && String.trim(&1)))
    |> validate_required([:label, :kind])
    |> validate_length(:label, max: @max_label)
    |> put_options()
    |> validate_options()
  end

  defp put_options(changeset) do
    case fetch_change(changeset, :options_text) do
      {:ok, text} -> put_change(changeset, :options, lines(text))
      :error -> changeset
    end
  end

  @doc "The non-empty lines of a text, without repetitions."
  def lines(text) when is_binary(text) do
    text
    |> String.split(~r/\r\n|\r|\n/)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  def lines(_), do: []

  defp validate_options(changeset) do
    if get_field(changeset, :kind) == :choice do
      options = get_field(changeset, :options) || []

      if length(options) < 2 or length(options) > @max_options or
           Enum.any?(options, &(String.length(&1) > @max_option)) do
        add_error(
          changeset,
          :options,
          dgettext("eventletter", "A choice needs two to ten options of at most 100 characters.")
        )
      else
        changeset
      end
    else
      put_change(changeset, :options, [])
    end
  end
end
