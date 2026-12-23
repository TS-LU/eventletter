defmodule KeilaWeb.CampaignPollBlocks do
  @moduledoc """
  "Insert a poll" in the campaign editor: the dialog with the running and
  drafted polls and the notes when the text of an inserted poll is out of date
  (`Keila.Polls.CampaignBlocks`). `KeilaWeb.CampaignBlocks` has what events and
  polls share.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  import Phoenix.LiveView, only: [attach_hook: 4, push_event: 3]
  import KeilaWeb.CampaignBlocks, only: [block_dialog: 1]

  alias Keila.Events.Emails
  alias Keila.Polls.CampaignBlocks
  alias KeilaWeb.CampaignPollBlocks.Content
  alias KeilaWeb.Router.Helpers, as: Routes

  @doc "Handles the events of the dialog, see `KeilaWeb.CampaignBlocks.attach/1`."
  def attach(socket) do
    socket
    |> assign(:poll_dialog, %{
      state: :loading,
      polls: [],
      with_button: MapSet.new(),
      more?: false,
      language: ""
    })
    |> assign_blocks()
    |> attach_hook(:eventletter_poll_blocks, :handle_event, &handle_event/3)
  end

  defp handle_event("poll-block-open", _params, socket), do: {:halt, load_polls(socket)}

  defp handle_event("poll-block-language", %{"language" => language}, socket)
       when is_binary(language),
       do: {:halt, update(socket, :poll_dialog, &%{&1 | language: language})}

  # Only a poll of this list can be inserted, so none of another project
  defp handle_event("poll-block-insert", %{"id" => id}, socket) do
    socket = load_polls(socket)

    case Enum.find(socket.assigns.poll_dialog.polls, &(&1.id == id)) do
      nil -> {:halt, socket}
      poll -> {:halt, insert(socket, poll)}
    end
  end

  defp handle_event("poll-block-" <> _, _params, socket), do: {:halt, socket}
  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp insert(socket, poll) do
    %{changeset: changeset, campaign: campaign, poll_dialog: dialog} = socket.assigns
    type = Ecto.Changeset.get_field(changeset, :settings).type

    CampaignBlocks.record(campaign.id, poll)

    socket
    |> assign_blocks()
    |> push_event("block-insert", %{
      block: Content.build(poll, CampaignBlocks.target(poll), type, dialog.language),
      message: dgettext("eventletter", "“%{title}” inserted.", title: poll.title)
    })
  end

  defp load_polls(socket) do
    {polls, more?} = CampaignBlocks.insertable(socket.assigns.current_project.id)

    with_button =
      for poll <- polls, CampaignBlocks.target(poll) != :invited, into: MapSet.new(), do: poll.id

    update(
      socket,
      :poll_dialog,
      &%{&1 | state: :loaded, polls: polls, with_button: with_button, more?: more?}
    )
  end

  @doc "Reads the inserted polls and their polls again."
  def refresh(socket), do: assign_blocks(socket)

  defp assign_blocks(socket),
    do: assign(socket, :poll_blocks, CampaignBlocks.list(socket.assigns.campaign))

  @doc "The dialog with the polls. It stands outside of the form of the campaign."
  attr :project_id, :string, required: true
  attr :dialog, :map, required: true

  def dialog(assigns) do
    ~H"""
    <.block_dialog
      id="poll-block-dialog"
      prefix="poll-block"
      title={dgettext("eventletter", "Insert a poll")}
      language={@dialog.language}
      default_language={dgettext("eventletter", "Same as the poll")}
    >
      <:hint>
        {dgettext(
          "eventletter",
          "You can edit the text afterwards. If the poll changes later, update it here yourself. A newsletter never contains a personal answer link."
        )}
      </:hint>
      <p :if={@dialog.state == :loading} role="alert" data-block-unavailable hidden>
        {dgettext("eventletter", "The polls could not be loaded. Please try again.")}
      </p>
      <p :if={@dialog.state == :loaded and @dialog.polls == []}>
        {dgettext("eventletter", "No running or drafted polls.")}
        <a
          class="underline"
          target="_blank"
          href={Routes.poll_path(KeilaWeb.Endpoint, :new, @project_id)}
        >
          {dgettext("polls", "Create poll")}
        </a>
      </p>
      <ul :if={@dialog.polls != []}>
        <li :for={poll <- @dialog.polls}>
          <button
            type="button"
            class="insert-block-dialog__entry"
            phx-click="poll-block-insert"
            phx-value-id={poll.id}
          >
            <span class="font-bold">{poll.title}</span>
            <span>{KeilaWeb.PollView.poll_kind_label(poll.kind)}</span>
            <span :if={poll.closes_at}>
              {dgettext("polls", "Answers until %{date}",
                date: Emails.format_datetime(poll.closes_at, poll.time_zone)
              )}
            </span>
            <span class="insert-block-dialog__note">
              {button_note(poll, MapSet.member?(@dialog.with_button, poll.id))}
            </span>
          </button>
        </li>
      </ul>
      <p :if={@dialog.more?}>
        {dgettext("eventletter", "Only the first 50 polls.")}
      </p>
    </.block_dialog>
    """
  end

  defp button_note(%{state: :draft}, _with_button?),
    do: dgettext("eventletter", "Not running yet: start it before you send")

  defp button_note(_poll, true), do: dgettext("eventletter", "With a button to the answer page")

  defp button_note(_poll, false), do: dgettext("eventletter", "No button: invited people only")

  @doc "The notes on inserted polls, see `KeilaWeb.CampaignBlocks.notes/1`."
  def notes(campaign, blocks) do
    for {block, poll} <- blocks, CampaignBlocks.mentioned?(campaign, block) do
      %{
        reasons:
          for(
            {reason, from} <- CampaignBlocks.reasons(block, poll),
            do: {reason, from, note(reason, block)}
          ),
        link:
          poll &&
            {dgettext("eventletter", "View poll"),
             Routes.poll_path(KeilaWeb.Endpoint, :show, campaign.project_id, poll.id)}
      }
    end
  end

  defp note(:deleted, block),
    do: dgettext("eventletter", "“%{title}” no longer exists.", title: block.title)

  defp note(:closed, block),
    do:
      dgettext("eventletter", "“%{title}” will take no more answers when this is sent.",
        title: block.title
      )

  defp note(:draft, block),
    do:
      dgettext("eventletter", "“%{title}” is not running yet. Start the poll before you send.",
        title: block.title
      )

  defp note(:changed, block),
    do:
      dgettext(
        "eventletter",
        "“%{title}” was changed after it was inserted. Please check the text.",
        title: block.title
      )
end
