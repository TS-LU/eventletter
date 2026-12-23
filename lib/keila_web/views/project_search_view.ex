defmodule KeilaWeb.ProjectSearchView do
  use KeilaWeb, :view
  use Phoenix.Component

  alias KeilaWeb.EventletterPermissions
  alias KeilaWeb.EventView
  alias KeilaWeb.PollView

  @doc "Heading of a section, named like the entry of the menu."
  @spec section_title(Keila.ProjectSearch.kind()) :: String.t()
  def section_title(:events), do: gettext("Events")
  def section_title(:polls), do: dgettext("polls", "Polls")
  def section_title(:campaigns), do: dgettext("eventletter", "Email campaigns")

  @doc "Label of the link to the list of a section."
  @spec list_label(Keila.ProjectSearch.kind()) :: String.t()
  def list_label(:events), do: dgettext("eventletter", "All events")
  def list_label(:polls), do: dgettext("eventletter", "All polls")
  def list_label(:campaigns), do: dgettext("eventletter", "All email campaigns")

  @doc """
  Page of a result, or `nil` if the role of the request does not open it. A
  sent campaign opens its numbers, any other one its editor.
  """
  @spec hit_path(Plug.Conn.t(), Keila.ProjectSearch.kind(), struct()) :: String.t() | nil
  def hit_path(conn, kind, item) do
    project_id = conn.assigns.current_project.id

    path =
      case kind do
        :events ->
          Routes.event_path(conn, :show, project_id, item.id)

        :polls ->
          Routes.poll_path(conn, :show, project_id, item.id)

        :campaigns when is_nil(item.sent_at) ->
          Routes.campaign_path(conn, :edit, project_id, item.id)

        :campaigns ->
          Routes.campaign_path(conn, :stats, project_id, item.id)
      end

    if EventletterPermissions.open?(conn, path), do: path
  end

  @doc "The date of a result."
  def hit_date(:events, event), do: EventView.format_when(event)

  def hit_date(:polls, poll),
    do: [dgettext("eventletter", "Created:"), " ", local_datetime_tag(poll.inserted_at)]

  def hit_date(:campaigns, %{sent_at: %DateTime{} = at}),
    do: [gettext("Sent at:"), " ", local_datetime_tag(at)]

  def hit_date(:campaigns, %{scheduled_for: %DateTime{} = at}),
    do: [gettext("Scheduled for:"), " ", local_datetime_tag(at)]

  def hit_date(:campaigns, campaign),
    do: [gettext("Updated at:"), " ", local_datetime_tag(campaign.updated_at)]

  @doc "The title of a result."
  def hit_title(:campaigns, campaign), do: campaign.subject
  def hit_title(_kind, item), do: item.title

  @doc "The second line of a result: state, type and place."
  def hit_details(:events, event),
    do: [EventView.state_label(event), event.type && event.type.name, event.location]

  def hit_details(:polls, poll), do: [PollView.state_label(poll.state)]
  def hit_details(:campaigns, _campaign), do: []

  @doc "One result. Without a page to open it is plain text."
  attr :href, :string, default: nil
  attr :date, :any, required: true
  attr :title, :string, required: true
  attr :details, :list, required: true

  def hit(assigns) do
    assigns = assign(assigns, :details, Enum.reject(assigns.details, &(&1 in [nil, ""])))

    ~H"""
    <a
      :if={@href}
      href={@href}
      class="grid gap-1 p-4 sm:grid-cols-[14rem,1fr] sm:items-center sm:gap-4 hover:bg-gray-700 focus:outline-none focus-visible:ring-2 focus-visible:ring-emerald-500"
    >
      <.hit_content date={@date} title={@title} details={@details} />
    </a>
    <div :if={!@href} class="grid gap-1 p-4 sm:grid-cols-[14rem,1fr] sm:items-center sm:gap-4">
      <.hit_content date={@date} title={@title} details={@details} />
    </div>
    """
  end

  defp hit_content(assigns) do
    ~H"""
    <span class="text-sm text-gray-300">{@date}</span>
    <span class="flex flex-col min-w-0 break-words">
      <span class="text-lg text-white">{@title}</span>
      <span :if={@details != []} class="text-sm text-gray-400">{Enum.join(@details, " · ")}</span>
    </span>
    """
  end
end
