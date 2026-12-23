defmodule KeilaWeb.ReplyModeHint do
  @moduledoc """
  Says what a reply mode means for the people on the list.

  Next to the field that chooses the mode the texts of all modes are part of
  the page, inside a `.reply-mode-choice` element together with the field; the
  stylesheet shows the one of the selected mode. Where the mode is fixed,
  only its text is shown.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events
  alias Keila.Events.Event

  @modes [:opt_in, :opt_out, :explicit, :info]

  @doc """
  The number of people on the list who count as coming when nobody has to
  reply, or `nil` for an event that is not saved yet.
  """
  @spec planned_people(Event.t()) :: non_neg_integer() | nil
  def planned_people(%Event{id: nil}), do: nil

  def planned_people(%Event{} = event) do
    counts = Events.counts(event)
    counts.pending + counts.planned + counts.accepted + counts.guests
  end

  attr(:id, :string, default: "reply-mode-hint")
  attr(:mode, :atom, default: nil, doc: "a fixed mode; all modes are rendered without it")
  attr(:named, :boolean, default: false, doc: "put the name of a fixed mode in front")
  attr(:people, :integer, default: nil)

  def hint(assigns) do
    assigns =
      assign(assigns, :modes, if(assigns.mode, do: known(assigns.mode), else: @modes))

    ~H"""
    <div :if={@modes != []} id={@id} class="p-3 ring-1 ring-gray-600 text-sm" aria-live="polite">
      <p :for={mode <- @modes} data-reply-mode={mode}>
        <strong :if={@named or is_nil(@mode)} class="reply-mode-name">
          {KeilaWeb.EventView.reply_mode_label(mode)}:
        </strong>
        {text(mode, @people)}
      </p>
    </div>
    """
  end

  defp known(mode) when mode in @modes, do: [mode]
  defp known(_mode), do: []

  defp text(:opt_in, _people),
    do:
      dgettext(
        "eventletter",
        "Only people who accept count. Anyone who does not reply is not planned."
      )

  defp text(:opt_out, people) when is_integer(people) and people > 0,
    do:
      dngettext(
        "eventletter",
        "Everyone is planned, currently %{count} person. People who cannot come decline. Anyone who does not reply counts as coming.",
        "Everyone is planned, currently %{count} people. People who cannot come decline. Anyone who does not reply counts as coming.",
        people
      )

  defp text(:opt_out, _people),
    do:
      dgettext(
        "eventletter",
        "Everyone is planned. People who cannot come decline. Anyone who does not reply counts as coming."
      )

  defp text(:explicit, _people),
    do:
      dgettext(
        "eventletter",
        "Everyone is asked to accept or decline. Anyone who does not reply stays open and does not count."
      )

  defp text(:info, _people),
    do:
      dgettext(
        "eventletter",
        "Nobody has to reply. There are no acceptances or refusals, and no public registration."
      )
end
