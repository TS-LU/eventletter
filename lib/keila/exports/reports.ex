defmodule Keila.Exports.Reports do
  @moduledoc """
  Tables of numbers about a campaign, an event, a date poll, a dossier or the
  campaigns of a period (ADR 0025). They name no person, so every level of
  exports except `off` may have them.
  """
  use KeilaWeb.Gettext

  alias Keila.CampaignGroups
  alias Keila.CampaignStats
  alias Keila.DossierStats
  alias Keila.Events
  alias Keila.Polls
  alias Keila.Polls.Poll

  @doc "A campaign: its numbers and the clicks per link."
  @spec campaign(Keila.Mailings.Campaign.t()) :: [Keila.Tables.sheet()]
  def campaign(campaign) do
    rows = CampaignStats.rows([campaign])

    links =
      Enum.map(DossierStats.links(rows), fn link ->
        url = link.url || dgettext("eventletter", "Personalised link targets")
        [url, link.clicks, link.emails, link.rate]
      end)

    [
      campaigns_sheet(dgettext("eventletter", "Email"), rows),
      {dgettext("eventletter", "Links"),
       [
         [
           dgettext("eventletter", "Link"),
           dgettext("eventletter", "Clicks"),
           dgettext("eventletter", "Emails with a click"),
           dgettext("eventletter", "Share of sent emails in %")
         ]
         | links
       ]}
    ]
  end

  @doc "An event: replies by kind and attendance."
  @spec event(Keila.Events.Event.t()) :: [Keila.Tables.sheet()]
  def event(event) do
    {participants, removed} =
      event |> Events.get_event_participants() |> Enum.split_with(& &1.contact_id)

    states =
      participants
      |> Enum.frequencies_by(& &1.state)
      |> Enum.sort()
      |> Enum.map(fn {state, count} -> [state_name(state, event.reply_mode), count] end)

    # Deleted contacts are a number only; their replies are not listed.
    removed_row =
      if removed == [], do: [], else: [[dgettext("eventletter", "Removed"), length(removed)]]

    attendance =
      participants
      |> Enum.reject(&is_nil(&1.attendance))
      |> Enum.frequencies_by(& &1.attendance)
      |> Enum.sort()
      |> Enum.map(fn {value, count} -> [attendance_name(value), count] end)

    [
      {dgettext("eventletter", "Replies"),
       [[dgettext("eventletter", "Reply"), dgettext("eventletter", "People")] | states] ++
         removed_row},
      {dgettext("eventletter", "Attendance"),
       [[dgettext("eventletter", "Attendance"), dgettext("eventletter", "People")] | attendance]}
    ]
  end

  @doc """
  A date poll: how many said what for each date. Of an open date poll only the
  number of answers and the chosen date, because its answers are deleted and
  this table is kept. For the same reason a small number is not given exactly,
  see `Keila.Polls.Open.min_final_count/0`.
  """
  @spec poll(Keila.Polls.Poll.t()) :: [Keila.Tables.sheet()]
  def poll(poll) do
    poll = Keila.Repo.preload(poll, :options)

    case Polls.Open.answer_counts([poll]) do
      %{} = open when map_size(open) == 0 -> invited_poll(poll)
      open -> open_poll(poll, open[poll.id])
    end
  end

  defp open_poll(poll, answered) do
    chosen =
      poll.options
      |> Enum.zip(Polls.option_labels(poll))
      |> Enum.find_value(fn {option, date} -> if option.id == poll.chosen_option_id, do: date end)

    note = if is_nil(answered), do: hidden_result_row(poll, true), else: []

    [
      {dgettext("eventletter", "Poll"),
       [
         [dgettext("eventletter", "Answered"), open_count(answered) || "–"],
         [dgettext("eventletter", "Fixed date"), chosen || "–"]
       ] ++ note}
    ]
  end

  defp open_count(nil), do: nil

  defp open_count(count) do
    min = Polls.Open.min_final_count()
    if count < min, do: dgettext("eventletter", "fewer than %{count}", count: min), else: count
  end

  defp invited_poll(poll) do
    totals = Polls.totals(poll)
    answers = Poll.answers(poll)
    missing? = Enum.any?(poll.options, &is_nil(totals[to_string(&1.id)]))

    rows =
      poll.options
      |> Enum.zip(Polls.option_labels(poll))
      |> Enum.map(fn {option, date} ->
        [
          date
          | Enum.map(answers, fn answer ->
              get_in(totals, [to_string(option.id), answer]) || "–"
            end)
        ]
      end)

    header = [
      if(poll.kind == :date,
        do: dgettext("eventletter", "Date"),
        else: dgettext("eventletter", "Option")
      )
      | Enum.map(answers, &answer_name/1)
    ]

    counts =
      Map.get(Polls.participant_counts([poll]), poll.id, %{total: 0, invited: 0, answered: 0})

    [
      {dgettext("eventletter", "Poll"),
       [
         [dgettext("eventletter", "On the list"), counts.total],
         [dgettext("eventletter", "Invited"), counts.invited],
         [dgettext("eventletter", "Answered"), counts.answered]
       ] ++ hidden_result_row(poll, missing?)},
      {dgettext("eventletter", "Dates"), [header | rows]}
    ]
  end

  defp answer_name(:yes), do: dgettext("eventletter", "Yes")
  defp answer_name(:maybe), do: dgettext("eventletter", "If need be")
  defp answer_name(:no), do: dgettext("eventletter", "No")

  # Explains the dashes in the table below.
  defp hidden_result_row(_poll, false), do: []
  defp hidden_result_row(poll, true), do: [["–", KeilaWeb.PollView.hidden_result_note(poll)]]

  @doc "A dossier: its campaigns, events and date polls."
  @spec dossier(Keila.CampaignGroups.Group.t()) :: [Keila.Tables.sheet()]
  def dossier(group) do
    rows = group |> CampaignGroups.list_campaigns() |> CampaignStats.rows()
    events = group |> CampaignGroups.list_events() |> DossierStats.events()

    events_rows =
      Enum.map(events, fn e ->
        [e.event.title, e.invited, e.replied, e.reply_rate, e.present, e.attendance_rate]
      end)

    polls_rows = group |> CampaignGroups.list_polls() |> dossier_polls()

    [
      campaigns_sheet(dgettext("eventletter", "Emails"), rows),
      {dgettext("eventletter", "Events"),
       [
         [
           dgettext("eventletter", "Event"),
           dgettext("eventletter", "Invited"),
           dgettext("eventletter", "Replied"),
           dgettext("eventletter", "Reply rate in %"),
           dgettext("eventletter", "Present"),
           dgettext("eventletter", "Attendance rate in %")
         ]
         | events_rows
       ]},
      {dgettext("eventletter", "Polls"),
       [
         [
           dgettext("eventletter", "Poll"),
           dgettext("eventletter", "Invited"),
           dgettext("eventletter", "Answered"),
           dgettext("eventletter", "Answer rate in %")
         ]
         | polls_rows
       ]}
    ]
  end

  # Polls with invited people and open date polls, which have only answers.
  defp dossier_polls(polls) do
    for row <- DossierStats.polls(polls) do
      answered = if row.invited, do: row.answered, else: open_count(row.answered)
      [row.poll.title, row.invited, answered, row.rate]
    end
  end

  @doc "The sent campaigns of a project in a period."
  @spec statistics([Keila.Mailings.Campaign.t()]) :: [Keila.Tables.sheet()]
  def statistics(campaigns) do
    [campaigns_sheet(dgettext("eventletter", "Emails"), CampaignStats.rows(campaigns))]
  end

  defp campaigns_sheet(name, rows) do
    header = [
      dgettext("eventletter", "Subject"),
      dgettext("eventletter", "Sent at (UTC)"),
      dgettext("eventletter", "Recipients"),
      dgettext("eventletter", "Sent"),
      dgettext("eventletter", "Failed"),
      dgettext("eventletter", "Opened"),
      dgettext("eventletter", "Clicked"),
      dgettext("eventletter", "Unsubscribed")
    ]

    body =
      Enum.map(rows, fn row ->
        [
          row.campaign.subject,
          Calendar.strftime(row.campaign.sent_at, "%Y-%m-%d %H:%M"),
          row.recipients,
          row.sent,
          row.failed,
          # Without tracking there is no number, not zero.
          if(row.tracked?, do: row.opened),
          if(row.tracked?, do: row.clicked),
          row.unsubscribed
        ]
      end)

    {name, [header | body]}
  end

  defp state_name(:planned, :opt_out), do: dgettext("eventletter", "Planned")
  defp state_name(state, _reply_mode), do: state_name(state)

  defp state_name(:planned), do: dgettext("eventletter", "Not invited yet")
  defp state_name(:pending), do: dgettext("eventletter", "No reply yet")
  defp state_name(:accepted), do: dgettext("eventletter", "Accepted")
  defp state_name(:declined), do: dgettext("eventletter", "Declined")
  defp state_name(:maybe), do: dgettext("eventletter", "Maybe")
  defp state_name(:waitlisted), do: dgettext("eventletter", "Waiting list")

  defp state_name(:cancelled_by_organiser),
    do: dgettext("eventletter", "Removed by the organiser")

  defp state_name(other), do: to_string(other)

  defp attendance_name(:present), do: dgettext("eventletter", "Present")
  defp attendance_name(:absent), do: dgettext("eventletter", "Absent")
  defp attendance_name(:excused), do: dgettext("eventletter", "Excused")
  defp attendance_name(other), do: to_string(other)
end
