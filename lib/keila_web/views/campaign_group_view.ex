defmodule KeilaWeb.CampaignGroupView do
  use KeilaWeb, :view
  use PhoenixHTMLHelpers

  alias Keila.Events.Emails
  alias KeilaWeb.DossierStatsComponents
  alias KeilaWeb.EventView
  alias KeilaWeb.PollView

  def tab_label(:timeline), do: dgettext("eventletter", "Timeline")
  def tab_label(:emails), do: dgettext("eventletter", "Emails")
  def tab_label(:events), do: gettext("Events")
  def tab_label(:polls), do: dgettext("polls", "Polls")
  def tab_label(:statistics), do: dgettext("eventletter", "Statistics")
  def tab_label(:settings), do: gettext("Settings")

  def tab_count(:emails, assigns), do: " (#{length(assigns.campaigns)})"
  def tab_count(:events, assigns), do: " (#{length(assigns.events)})"
  def tab_count(:polls, assigns), do: " (#{length(assigns.polls)})"
  def tab_count(_tab, _assigns), do: ""

  def campaign_option(campaign),
    do: %{id: campaign.id, title: campaign.subject, note: campaign_note(campaign)}

  def event_option(event), do: %{id: event.id, title: event.title, note: event_note(event)}
  def poll_option(poll), do: %{id: poll.id, title: poll.title, note: poll_note(poll)}

  def campaign_note(%{sent_at: nil, scheduled_for: nil}), do: dgettext("eventletter", "Draft")

  def campaign_note(%{sent_at: nil} = campaign),
    do: [gettext("Scheduled for:"), " ", local_datetime_tag(campaign.scheduled_for)]

  def campaign_note(campaign), do: local_datetime_tag(campaign.sent_at)

  def event_note(event),
    do: "#{EventView.format_when(event)} · #{EventView.state_label(event)}"

  def poll_note(poll), do: PollView.state_label(poll.state)

  def entry_label(:campaign_sent), do: dgettext("eventletter", "Email sent")
  def entry_label(:campaign_scheduled), do: dgettext("eventletter", "Email scheduled")
  def entry_label(:campaign_draft), do: dgettext("eventletter", "Email draft")
  def entry_label(:invitation), do: dgettext("eventletter", "Invitations sent")
  def entry_label(:event), do: dgettext("eventletter", "Date of the event")
  def entry_label(:poll_draft), do: dgettext("eventletter", "Poll, draft")
  def entry_label(:poll_start), do: dgettext("eventletter", "Poll started")
  def entry_label(:poll_end), do: dgettext("eventletter", "Poll ends")

  def entry_title(%{item: %Keila.Mailings.Campaign{subject: subject}}), do: subject
  def entry_title(%{item: %{title: title}}), do: title

  def entry_time(%{at: at, item: %Keila.Events.Event{time_zone: tz}}),
    do: Emails.format_datetime(at, tz)

  def entry_time(%{at: at, item: %Keila.Polls.Poll{time_zone: tz}}),
    do: Emails.format_datetime(at, tz)

  def entry_time(%{at: at}), do: local_datetime_tag(at)

  def entry_path(conn, project_id, %{kind: :campaign_sent, item: campaign}),
    do: Routes.campaign_path(conn, :stats, project_id, campaign.id)

  def entry_path(conn, project_id, %{item: %Keila.Mailings.Campaign{id: id}}),
    do: Routes.campaign_path(conn, :edit, project_id, id)

  def entry_path(conn, project_id, %{item: %Keila.Events.Event{id: id}}),
    do: Routes.event_path(conn, :show, project_id, id)

  def entry_path(conn, project_id, %{item: %Keila.Polls.Poll{id: id}}),
    do: Routes.poll_path(conn, :show, project_id, id)

  def personalised_links, do: dgettext("eventletter", "Personalised link targets")

  def link_entries(links) do
    Enum.map(links, fn link ->
      %{
        title: link.url || personalised_links(),
        href: nil,
        figures: [
          {dgettext("eventletter", "Clicks"), link.clicks},
          {dgettext("eventletter", "Emails with a click"), link.emails},
          {dgettext("eventletter", "Share of sent emails"), percent(link.rate)}
        ]
      }
    end)
  end

  def event_entries(conn, project_id, entries) do
    Enum.map(entries, fn entry ->
      %{
        title: entry.event.title,
        href: Routes.event_path(conn, :show, project_id, entry.event.id),
        figures: [
          {dgettext("eventletter", "Invited"), entry.invited},
          {dgettext("eventletter", "Replies"), entry.replied},
          {dgettext("eventletter", "Reply rate"), percent(entry.reply_rate)},
          {dgettext("eventletter", "Present"), entry.present},
          {dgettext("eventletter", "Attendance rate"), percent(entry.attendance_rate)}
        ]
      }
    end)
  end

  def poll_entries(conn, project_id, entries) do
    Enum.map(entries, fn entry ->
      %{
        title: entry.poll.title,
        href: Routes.poll_path(conn, :show, project_id, entry.poll.id),
        figures: [
          {dgettext("eventletter", "Invited"), entry.invited || "–"},
          {dgettext("eventletter", "Answered"), entry.answered || "–"},
          {dgettext("eventletter", "Participation"), percent(entry.rate)}
        ]
      }
    end)
  end

  def comparison_entries(conn, project_id, entries) do
    Enum.map(entries, fn entry ->
      %{
        title: entry.group.name,
        href:
          Routes.campaign_group_path(conn, :show, project_id, entry.group.id, tab: :statistics),
        figures: [
          {dgettext("eventletter", "Sent"), entry.sent},
          {dgettext("eventletter", "Opened"), percent(entry.opened)},
          {dgettext("eventletter", "Clicked"), percent(entry.clicked)},
          {dgettext("eventletter", "Reply rate"), percent(entry.replied)},
          {dgettext("eventletter", "Attendance rate"), percent(entry.attended)},
          {dgettext("eventletter", "Participation"), percent(entry.answered)}
        ]
      }
    end)
  end

  defp percent(rate), do: DossierStatsComponents.percent(rate)
end
