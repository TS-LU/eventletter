defmodule KeilaWeb.CampaignEventBlocks do
  @moduledoc """
  "Insert an event" in the campaign editor: the dialog with the next events and
  the notes when the text of an inserted event is out of date
  (`Keila.Events.CampaignBlocks`). `KeilaWeb.CampaignBlocks` has what events
  and polls share.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  import Phoenix.LiveView, only: [attach_hook: 4, push_event: 3]
  import KeilaWeb.CampaignBlocks, only: [block_dialog: 1]

  alias Keila.Events.{CampaignBlocks, Emails}
  alias KeilaWeb.CampaignEventBlocks.Content
  alias KeilaWeb.Router.Helpers, as: Routes

  @doc "Handles the events of the dialog, see `KeilaWeb.CampaignBlocks.attach/1`."
  def attach(socket) do
    socket
    |> assign(:event_dialog, %{state: :loading, events: [], more?: false, language: ""})
    |> assign_blocks()
    |> attach_hook(:eventletter_event_blocks, :handle_event, &handle_event/3)
  end

  defp handle_event("event-block-open", _params, socket), do: {:halt, load_events(socket)}

  defp handle_event("event-block-language", %{"language" => language}, socket)
       when is_binary(language),
       do: {:halt, update(socket, :event_dialog, &%{&1 | language: language})}

  defp handle_event("event-block-insert", %{"id" => id}, socket) do
    socket = load_events(socket)

    case Enum.find(socket.assigns.event_dialog.events, fn {event, _button} -> event.id == id end) do
      nil -> {:halt, socket}
      {event, button} -> {:halt, insert(socket, event, button)}
    end
  end

  defp handle_event("event-block-" <> _, _params, socket), do: {:halt, socket}
  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp insert(socket, event, button) do
    %{changeset: changeset, campaign: campaign, event_dialog: dialog} = socket.assigns
    type = Ecto.Changeset.get_field(changeset, :settings).type

    CampaignBlocks.record(campaign.id, event, button)

    socket
    |> assign_blocks()
    |> push_event("block-insert", %{
      block: Content.build(event, button, type, dialog.language),
      message: dgettext("eventletter", "“%{title}” inserted.", title: event.title)
    })
  end

  defp load_events(socket) do
    {events, more?} = CampaignBlocks.insertable(socket.assigns.current_project.id)
    events = Enum.map(events, &{&1, CampaignBlocks.button(&1)})
    update(socket, :event_dialog, &%{&1 | state: :loaded, events: events, more?: more?})
  end

  @doc "Reads the inserted events and their events again."
  def refresh(socket), do: assign_blocks(socket)

  defp assign_blocks(socket),
    do: assign(socket, :event_blocks, CampaignBlocks.list(socket.assigns.campaign))

  @doc "The dialog with the next events. It stands outside of the form of the campaign."
  attr :project_id, :string, required: true
  attr :dialog, :map, required: true

  def dialog(assigns) do
    ~H"""
    <.block_dialog
      id="event-block-dialog"
      prefix="event-block"
      title={dgettext("eventletter", "Insert an event")}
      language={@dialog.language}
      default_language={dgettext("eventletter", "Same as the event")}
    >
      <:hint>
        {dgettext(
          "eventletter",
          "You can edit the text afterwards. If the event changes later, update it here yourself."
        )}
      </:hint>
      <p :if={@dialog.state == :loading} role="alert" data-block-unavailable hidden>
        {dgettext("eventletter", "The events could not be loaded. Please try again.")}
      </p>
      <p :if={@dialog.state == :loaded and @dialog.events == []}>
        {dgettext("eventletter", "No upcoming events.")}
        <a
          class="underline"
          target="_blank"
          href={Routes.event_path(KeilaWeb.Endpoint, :new, @project_id)}
        >
          {dgettext("eventletter", "Create event")}
        </a>
      </p>
      <ul :if={@dialog.events != []}>
        <li :for={{event, button} <- @dialog.events}>
          <button
            type="button"
            class="insert-block-dialog__entry"
            phx-click="event-block-insert"
            phx-value-id={event.id}
          >
            <span class="font-bold">{event.title}</span>
            <span>{Emails.format_when(event)}</span>
            <span :if={event.location}>{event.location}</span>
            <span class="insert-block-dialog__note">{button_note(button)}</span>
          </button>
        </li>
      </ul>
      <p :if={@dialog.more?}>
        {dgettext("eventletter", "The next 50 events.")}
      </p>
    </.block_dialog>
    """
  end

  defp button_note({:register, _}), do: dgettext("eventletter", "With button “Register”")
  defp button_note({:link, _}), do: dgettext("eventletter", "With button “More information”")
  defp button_note({:none, :draft}), do: dgettext("eventletter", "No button: still a draft")

  defp button_note({:none, :invited}),
    do: dgettext("eventletter", "No button: invited people only")

  defp button_note({:none, :no_registration}),
    do: dgettext("eventletter", "No button: no registration")

  defp button_note({:none, :closed}),
    do: dgettext("eventletter", "No button: registration closed")

  defp button_note({:none, :full}), do: dgettext("eventletter", "No button: fully booked")

  @doc "The notes on inserted events, see `KeilaWeb.CampaignBlocks.notes/1`."
  def notes(campaign, blocks, now) do
    for {block, event} <- blocks, CampaignBlocks.mentioned?(campaign, block) do
      entry = %{block: block, event: event}

      %{
        reasons:
          for(
            {reason, from} <- CampaignBlocks.reasons(block, event, now),
            do: {reason, from, note(reason, entry)}
          ),
        link:
          event &&
            {dgettext("eventletter", "View event"),
             Routes.event_path(KeilaWeb.Endpoint, :show, campaign.project_id, event.id)}
      }
    end
  end

  defp note(:deleted, %{block: block}),
    do: dgettext("eventletter", "“%{title}” no longer exists.", title: block.title)

  defp note(:cancelled, %{block: block}),
    do: dgettext("eventletter", "“%{title}” is cancelled.", title: block.title)

  defp note(:started, %{block: block}),
    do:
      dgettext("eventletter", "“%{title}” will have started when this is sent.",
        title: block.title
      )

  defp note(:closed, %{block: block}),
    do: dgettext("eventletter", "“%{title}” no longer takes registrations.", title: block.title)

  defp note(:changed, %{block: block, event: event}) do
    now =
      [
        event.title != block.title && event.title,
        Emails.format_when(event),
        event.location,
        event.meeting_point != block.meeting_point && event.meeting_point,
        CampaignBlocks.new_link(block, event)
      ]
      |> Enum.filter(&(is_binary(&1) and &1 != ""))
      |> Enum.join(", ")

    dgettext("eventletter", "“%{title}” was changed after it was inserted. Now: %{details}.",
      title: block.title,
      details: now
    )
  end
end
