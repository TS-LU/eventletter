defmodule KeilaWeb.CampaignPlaceholders do
  @moduledoc """
  Warns in the send and schedule dialogs of a campaign when a placeholder
  from a template, such as `[DATE]`, is still in the subject or text
  (ADR 0010). It also names words such as `%Vornamme%` that are no
  placeholder of `Keila.SimplePlaceholders`, and placeholders in the preview
  text, which is sent as written.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.SimplePlaceholders

  # Square brackets around capital letters, digits, spaces, dots or dashes,
  # e.g. [DATE], [DATUM], [LIEU], [YEAR 2027]. Markdown links like
  # [read more](...) are lower case and not matched.
  @pattern ~r/\[[\p{Lu}][\p{Lu}\d _.\-]{0,30}\]/u

  @text_fields [:subject, :preview_text, :text_body, :html_body, :mjml_body]
  @map_fields [:json_body, :text_content, :html_content, :mjml_content]

  @doc "Placeholders left in a campaign, in order of appearance, without duplicates."
  @spec find(map()) :: [String.t()]
  def find(campaign) do
    campaign
    |> texts(@text_fields)
    |> Enum.flat_map(&Regex.scan(@pattern, &1))
    |> List.flatten()
    |> Enum.uniq()
  end

  @doc "Words between percent signs in the subject and text that are no placeholder."
  @spec find_unknown(map()) :: [String.t()]
  def find_unknown(campaign) do
    campaign
    |> texts(@text_fields -- [:preview_text])
    |> Enum.flat_map(&SimplePlaceholders.unknown/1)
    |> Enum.uniq()
  end

  defp texts(campaign, text_fields),
    do: Enum.flat_map(text_fields ++ @map_fields, &strings(Map.get(campaign, &1)))

  # Editor content is searched text by text: in JSON a line break is the
  # letter "n" after a backslash and would hide the word that follows
  defp strings(text) when is_binary(text), do: [text]
  defp strings(list) when is_list(list), do: Enum.flat_map(list, &strings/1)

  defp strings(map) when is_map(map) and not is_struct(map),
    do: map |> Map.values() |> strings()

  defp strings(_other), do: []

  attr :changeset, Ecto.Changeset, required: true

  @doc "The warnings, or nothing when no placeholder is left."
  def warning(assigns) do
    campaign = Ecto.Changeset.apply_changes(assigns.changeset)

    assigns =
      assigns
      |> assign(:found, find(campaign))
      |> assign(:unknown, find_unknown(campaign))
      |> assign(:in_preview, Enum.uniq(SimplePlaceholders.all(campaign.preview_text || "")))

    ~H"""
    <.note :if={@found != []} name="placeholders">
      {dgettext(
        "eventletter",
        "Still contains placeholders: %{list}. Replace them before sending.",
        list: Enum.join(@found, ", ")
      )}
    </.note>
    <.note :if={@unknown != []} name="unknown-placeholders">
      {dgettext(
        "eventletter",
        "Unknown placeholders: %{list}. They are sent as written.",
        list: Enum.join(@unknown, ", ")
      )}
    </.note>
    <.note :if={@in_preview != []} name="preview-text-placeholders">
      {dgettext(
        "eventletter",
        "Placeholders do not work in the preview text: %{list}.",
        list: Enum.join(@in_preview, ", ")
      )}
    </.note>
    """
  end

  attr :name, :string, required: true
  slot :inner_block, required: true

  defp note(assigns) do
    ~H"""
    <p class="bg-yellow-200 text-black p-3 rounded my-2" role="alert" data-test={@name}>
      {render_slot(@inner_block)}
    </p>
    """
  end
end
