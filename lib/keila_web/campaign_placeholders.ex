defmodule KeilaWeb.CampaignPlaceholders do
  @moduledoc """
  Warns in the send and schedule dialogs of a campaign when a placeholder
  from a template, such as `[DATE]`, is still in the subject or text
  (ADR 0010).
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  # Square brackets around capital letters, digits, spaces, dots or dashes,
  # e.g. [DATE], [DATUM], [LIEU], [YEAR 2027]. Markdown links like
  # [read more](...) are lower case and not matched.
  @pattern ~r/\[[\p{Lu}][\p{Lu}\d _.\-]{0,30}\]/u

  @text_fields [:subject, :preview_text, :text_body, :html_body, :mjml_body]
  @map_fields [:json_body, :text_content, :html_content, :mjml_content]

  @doc "Placeholders left in a campaign, in order of appearance, without duplicates."
  @spec find(map()) :: [String.t()]
  def find(campaign) do
    texts =
      Enum.map(@text_fields, &Map.get(campaign, &1)) ++
        Enum.map(@map_fields, &encode(Map.get(campaign, &1)))

    texts
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.flat_map(&Regex.scan(@pattern, &1))
    |> List.flatten()
    |> Enum.uniq()
  end

  defp encode(nil), do: nil
  defp encode(map) when is_map(map), do: Jason.encode!(map)
  defp encode(other), do: to_string(other)

  attr :changeset, Ecto.Changeset, required: true

  @doc "The warning, or nothing when no placeholder is left."
  def warning(assigns) do
    assigns =
      assign(assigns, :found, find(Ecto.Changeset.apply_changes(assigns.changeset)))

    ~H"""
    <%= if @found != [] do %>
      <p class="bg-yellow-200 text-black p-3 rounded my-2" role="alert" data-test="placeholders">
        {dgettext(
          "eventletter",
          "Still contains placeholders: %{list}. Replace them before sending.",
          list: Enum.join(@found, ", ")
        )}
      </p>
    <% end %>
    """
  end
end
