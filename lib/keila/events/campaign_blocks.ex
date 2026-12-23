defmodule Keila.Events.CampaignBlocks do
  @moduledoc """
  Events inserted into newsletters.

  The block itself is ordinary content of the newsletter, written once when it
  is inserted; the renderers know nothing about it. This module remembers which
  event it was and what it looked like at that moment, so that the send and
  schedule dialogs can say when the text is out of date.

  An entry counts only while the title or the link of the event is still in
  the newsletter, so a block that was deleted causes no warning.
  """
  use Keila.Repo

  alias Keila.Events
  alias Keila.Events.{CampaignBlock, Event, Ics, Registrations}
  alias Keila.Mailings.{BlockText, Campaign}

  @type button :: {:register | :link, String.t()} | {:none, no_button()}
  @type no_button :: :draft | :invited | :no_registration | :closed | :full
  @type reason :: :deleted | :cancelled | :started | :changed | :closed

  @snapshot [
    :title,
    :starts_at,
    :ends_at,
    :time_zone,
    :all_day,
    :location,
    :meeting_point
  ]

  @max_listed 50

  @doc """
  The next events of a project that can be inserted, and whether there are
  more of them.
  """
  @spec insertable(Keila.Projects.Project.id()) :: {[Event.t()], boolean()}
  def insertable(project_id) do
    {events, rest} =
      project_id
      |> Events.get_project_events(period: :upcoming, states: [:draft, :published])
      |> Enum.split(@max_listed)

    {events, rest != []}
  end

  @doc "The button the block of an event gets, or why it has none."
  @spec button(Event.t(), DateTime.t()) :: button()
  def button(%Event{} = event, now \\ DateTime.utc_now()) do
    cond do
      takes_registrations?(event, now) -> {:register, registration_url(event)}
      event.external_url -> {:link, event.external_url}
      event.state == :draft -> {:none, :draft}
      event.visibility == :invited -> {:none, :invited}
      event.reply_mode == :info -> {:none, :no_registration}
      Registrations.open?(event, now) -> {:none, :full}
      true -> {:none, :closed}
    end
  end

  defp takes_registrations?(event, now),
    do: Registrations.open?(event, now) and not Registrations.full?(event)

  defp registration_url(event),
    do: registration_url(event, Keila.PublicAddress.segment(event))

  defp registration_url(_event, segment),
    do: KeilaWeb.Router.Helpers.public_registration_url(KeilaWeb.Endpoint, :new, segment)

  @doc "Remembers the event as it is now. A later insertion replaces an earlier one."
  @spec record(Campaign.id(), Event.t(), button()) :: CampaignBlock.t()
  def record(campaign_id, %Event{} = event, button) do
    {kind, url} =
      case button do
        {:none, _why} -> {:none, nil}
        with_url -> with_url
      end

    CampaignBlock
    |> struct!(Map.take(event, @snapshot))
    |> struct!(campaign_id: campaign_id, event_id: event.id, button: kind, button_url: url)
    |> Repo.insert!(
      on_conflict: {:replace, [:button, :button_url | @snapshot]},
      conflict_target: [:campaign_id, :event_id]
    )
  end

  @doc "Takes the entries along when a campaign is copied."
  @spec copy(Campaign.t(), Campaign.t()) :: :ok
  def copy(%Campaign{} = from_campaign, %Campaign{} = to_campaign) do
    fields = [:event_id, :button, :button_url | @snapshot]

    from(b in CampaignBlock, where: b.campaign_id == ^from_campaign.id)
    |> Repo.all()
    |> Enum.map(&(&1 |> Map.take(fields) |> Map.put(:campaign_id, to_campaign.id)))
    |> then(&Repo.insert_all(CampaignBlock, &1))

    :ok
  end

  @doc "The entries of a campaign with their events as they are now, `nil` for a deleted one."
  @spec list(Campaign.t()) :: [{CampaignBlock.t(), Event.t() | nil}]
  def list(%Campaign{id: id, project_id: project_id}) do
    from(b in CampaignBlock,
      left_join: e in Event,
      on: e.id == b.event_id and e.project_id == ^project_id,
      where: b.campaign_id == ^id,
      order_by: [asc: b.starts_at, asc: b.event_id],
      select: {b, e}
    )
    |> Repo.all()
  end

  @doc """
  Why the text of a block may be wrong, the most important reason first. Some
  reasons depend on when the newsletter is sent: these come with the time from
  which they apply, the others with `nil`.
  """
  @spec reasons(CampaignBlock.t(), Event.t() | nil, DateTime.t()) ::
          [{reason(), DateTime.t() | nil}]
  def reasons(block, event, now \\ DateTime.utc_now())

  def reasons(%CampaignBlock{}, nil, _now), do: [{:deleted, nil}]

  def reasons(%CampaignBlock{} = block, %Event{} = event, now) do
    if Ics.cancelled?(event) do
      [{:cancelled, nil}]
    else
      [{:started, started_from(event)}] ++
        if(outdated?(block, event), do: [{:changed, nil}], else: []) ++
        if(block.button == :register, do: [{:closed, closed_from(event, now)}], else: [])
    end
  end

  # An all-day event has started for certain when its first day is over.
  defp started_from(%Event{all_day: false} = event), do: event.starts_at

  defp started_from(event) do
    next_day =
      event.starts_at
      |> DateTime.shift_zone!(event.time_zone)
      |> DateTime.to_date()
      |> Date.add(1)

    case DateTime.new(next_day, ~T[00:00:00], event.time_zone) do
      {:ok, midnight} -> midnight
      {:ambiguous, first, _second} -> first
      {:gap, _before, just_after} -> just_after
    end
    |> DateTime.shift_zone!("Etc/UTC")
  end

  defp closed_from(event, now) do
    if takes_registrations?(event, now),
      do: Enum.min([event.starts_at | List.wrap(event.reply_deadline)], DateTime)
  end

  defp outdated?(block, event) do
    Map.take(block, @snapshot) != Map.take(event, @snapshot) or new_link(block, event) != nil
  end

  @doc "The link of the event when the button of the block leads to an older one."
  @spec new_link(CampaignBlock.t(), Event.t()) :: String.t() | nil
  def new_link(%CampaignBlock{button: :link, button_url: url}, %Event{external_url: now})
      when url != now,
      do: now || ""

  def new_link(%CampaignBlock{button: :register, button_url: url}, %Event{id_address: false} = e) do
    if url == registration_url(e, e.id), do: registration_url(e)
  end

  def new_link(_block, _event), do: nil

  @doc "Whether the title or the link of the event is still in the text of the campaign."
  @spec mentioned?(Campaign.t(), CampaignBlock.t()) :: boolean()
  def mentioned?(%Campaign{} = campaign, %CampaignBlock{} = block),
    do: BlockText.mentioned?(campaign, block.title, block.button_url)
end
