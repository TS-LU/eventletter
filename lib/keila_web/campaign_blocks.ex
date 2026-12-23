defmodule KeilaWeb.CampaignBlocks do
  @moduledoc """
  What the campaign editor has for inserting events and polls
  (`KeilaWeb.CampaignEventBlocks`, `KeilaWeb.CampaignPollBlocks`): the buttons
  below the subject, the frame of the two dialogs and the notes in the send and
  schedule dialogs.

  The page gets finished content from the server
  (`KeilaWeb.CampaignBlocks.Content`); `assets/js/editor/block-dialogs.js` puts
  it into the editor that is open.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  import Phoenix.LiveView, only: [attach_hook: 4]
  alias Phoenix.LiveView.JS

  alias KeilaWeb.{CampaignEventBlocks, CampaignPollBlocks}

  @doc """
  Handles the events of both dialogs. Attach it after the checks of the sign-in
  and the role, which then apply to these events as well.
  """
  def attach(socket) do
    socket
    |> CampaignEventBlocks.attach()
    |> CampaignPollBlocks.attach()
    |> attach_hook(:eventletter_block_notes, :handle_event, &handle_event/3)
  end

  # The dialogs for sending and scheduling were opened
  defp handle_event("block-refresh", _params, socket),
    do: {:halt, socket |> CampaignEventBlocks.refresh() |> CampaignPollBlocks.refresh()}

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  @doc "The buttons below the subject."
  attr :project_id, :string, required: true

  def toolbar(assigns) do
    assigns =
      assign(assigns, :signature, KeilaWeb.VisualEditor.club(assigns.project_id).signature)

    ~H"""
    <div class="flex flex-col sm:flex-row sm:flex-wrap sm:items-center gap-2">
      <button
        type="button"
        class="button w-full sm:w-auto justify-center"
        style="min-height: 2.75rem"
        phx-click="event-block-open"
        data-block-open="event-block-dialog"
      >
        {dgettext("eventletter", "Insert an event")}
      </button>
      <button
        type="button"
        class="button w-full sm:w-auto justify-center"
        style="min-height: 2.75rem"
        phx-click="poll-block-open"
        data-block-open="poll-block-dialog"
      >
        {dgettext("eventletter", "Insert a poll")}
      </button>
      <p id="block-status" phx-update="ignore" data-signature={@signature}>
        <span role="status" data-block-message></span>
        <button type="button" class="underline touch-target" data-block-undo hidden>
          {dgettext("eventletter", "Undo")}
        </button>
        <span role="alert" data-block-failed hidden>
          {dgettext("eventletter", "This could not be inserted. Please try again.")}
        </span>
      </p>
    </div>
    """
  end

  @doc """
  The frame of a dialog with a list of things to insert. It stands outside of
  the form of the campaign. The events of the dialog start with `prefix`.
  """
  attr :id, :string, required: true
  attr :prefix, :string, required: true
  attr :title, :string, required: true
  attr :language, :string, required: true
  attr :default_language, :string, required: true
  slot :hint, required: true
  slot :inner_block, required: true

  def block_dialog(assigns) do
    ~H"""
    <dialog
      id={@id}
      class="insert-block-dialog"
      aria-labelledby={"#{@id}-title"}
      phx-mounted={JS.ignore_attributes("open")}
      data-block-dialog
    >
      <div class="insert-block-dialog__body">
        <h2 id={"#{@id}-title"} tabindex="-1" class="text-2xl font-bold focus:outline-none">
          {@title}
        </h2>
        <p>{render_slot(@hint)}</p>
        <form
          id={"#{@prefix}-language"}
          phx-change={"#{@prefix}-language"}
          phx-submit={"#{@prefix}-none"}
        >
          <label class="flex flex-col gap-1">
            <span class="font-semibold">{dgettext("eventletter", "Language of the block")}</span>
            <select name="language" class="text-black">
              <option value="" selected={@language == ""}>{@default_language}</option>
              <option
                :for={language <- KeilaWeb.CampaignBlocks.Content.languages()}
                value={language}
                selected={@language == language}
              >
                {KeilaWeb.ProjectSettingsView.language_name(language)}
              </option>
            </select>
          </label>
        </form>

        <div class="insert-block-dialog__list">
          {render_slot(@inner_block)}
        </div>

        <form method="dialog" class="flex justify-end">
          <button class="button button--text" style="min-height: 2.75rem">
            {dgettext("eventletter", "Cancel")}
          </button>
        </form>
      </div>
    </dialog>
    """
  end

  @doc """
  One line for each inserted event or poll whose text is out of date. In the
  schedule dialog (`mode="schedule"`) the page itself picks the line that fits
  the chosen time, because that time is only known there.
  """
  attr :id, :string, required: true
  attr :mode, :string, required: true, values: ~w(send schedule)
  attr :changeset, Ecto.Changeset, required: true
  attr :events, :list, required: true
  attr :polls, :list, required: true

  def notes(assigns) do
    campaign = Ecto.Changeset.apply_changes(assigns.changeset)
    now = DateTime.utc_now()
    send_at = if assigns.mode == "schedule", do: campaign.scheduled_for || now, else: now

    entries =
      (CampaignEventBlocks.notes(campaign, assigns.events, now) ++
         CampaignPollBlocks.notes(campaign, assigns.polls))
      |> Enum.map(fn %{reasons: reasons} = entry ->
        shown = Enum.find(reasons, fn {_, from, _} -> applies?(from, send_at) end)
        reasons = if assigns.mode == "send", do: List.wrap(shown), else: reasons
        Map.merge(entry, %{reasons: reasons, shown: shown})
      end)
      |> Enum.reject(&(&1.reasons == []))

    assigns = assign(assigns, :entries, entries)

    ~H"""
    <div id={@id} phx-hook="BlockNotes" data-mode={@mode}>
      <div
        :if={@entries != []}
        class="bg-yellow-200 text-black p-3 rounded my-2 space-y-2"
        role="alert"
        data-test="block-notes"
        data-block-notes
        hidden={Enum.all?(@entries, &is_nil(&1.shown))}
      >
        <div :for={entry <- @entries} hidden={is_nil(entry.shown)} data-block-note>
          <span
            :for={{reason, from, text} <- entry.reasons}
            hidden={{reason, from, text} != entry.shown}
            data-from={from && DateTime.to_iso8601(from)}
            data-reason={reason}
          >
            {text}
          </span>
          <a :if={entry.link} class="underline" target="_blank" href={elem(entry.link, 1)}>
            {elem(entry.link, 0)}
          </a>
        </div>
      </div>
    </div>
    """
  end

  defp applies?(nil, _send_at), do: true
  defp applies?(from, send_at), do: DateTime.compare(from, send_at) != :gt
end
