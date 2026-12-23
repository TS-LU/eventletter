defmodule Keila.Archive.Documents do
  @moduledoc """
  What the archive PDF of an email, an event, a date poll or a dossier says
  (ADR 0026). It holds the contents, numbers and history and names no
  recipient or participant, nor who made the file. Attached files are taken
  as they are.

  Everything is only read.
  """
  use Keila.Repo
  use KeilaWeb.Gettext

  alias Keila.Archive.Text
  alias Keila.CampaignGroups
  alias Keila.CampaignResends
  alias Keila.CampaignStats
  alias Keila.Contacts.Contact
  alias Keila.DossierStats
  alias Keila.Events
  alias Keila.Events.EventMessages
  alias Keila.Exports.Reports
  alias Keila.Mailings
  alias Keila.Mailings.{Campaign, CampaignAttachments, CampaignRenderer}
  alias Keila.ProjectSettings

  @default_time_zone "Europe/Luxembourg"

  @doc """
  The document of an item. `opts` needs `:project`.
  """
  @spec build(:email | :event | :poll | :dossier, struct(), keyword()) ::
          Keila.Archive.document()
  def build(kind, item, opts) do
    project = Keyword.fetch!(opts, :project)

    context = %{
      project: project,
      time_zone: ProjectSettings.get_or_new(project.id).time_zone || @default_time_zone
    }

    part = part(kind, item, context)

    meta =
      [[dgettext("eventletter", "Project"), project.name]] ++
        part.meta ++
        [
          [dgettext("eventletter", "Created"), datetime(DateTime.utc_now(), context)],
          [dgettext("eventletter", "Times in"), context.time_zone]
        ]

    %{
      title: part.title,
      kind: part.kind,
      lang: Gettext.get_locale(KeilaWeb.Gettext.Backend),
      footer: "#{project.name} · #{part.title}",
      meta: Enum.map(meta, fn [label, value] -> [label, cell(value)] end),
      sections: part.sections,
      files: part.files,
      attachments: part.attachments
    }
  end

  @doc false
  def unreadable_section(captions) do
    %{
      heading: dgettext("eventletter", "Files without a preview"),
      blocks: [
        note(
          dgettext(
            "eventletter",
            "These files cannot be shown page by page. They are attached to this PDF."
          )
        ),
        text(captions)
      ]
    }
  end

  defp part(:email, %Campaign{} = campaign, context) do
    rows = CampaignStats.rows([campaign])
    preview = CampaignRenderer.render_preview(campaign, sample_contact())

    paragraphs =
      if preview.html_body,
        do: Text.from_html(preview.html_body),
        else: Text.paragraphs(preview.text_body)

    mail = %{
      subject: preview.subject,
      from: sender_name(context, campaign.sender_id),
      preview: campaign.preview_text,
      paragraphs: paragraphs
    }

    %{
      kind: dgettext("eventletter", "Email"),
      title: campaign.subject,
      meta: [
        [dgettext("eventletter", "Sent at"), sent_at(campaign, context)],
        [
          dgettext("eventletter", "Segment"),
          (campaign.segment && campaign.segment.name) || dgettext("eventletter", "All contacts")
        ]
      ],
      sections: [mail_section(dgettext("eventletter", "Email"), mail)] ++ sending(rows, context),
      files: html_file("email.html", preview.html_body),
      attachments: campaign_attachments(campaign)
    }
  end

  defp part(:event, event, context) do
    invitation = Keila.Events.EmailPreview.content(event, :invitation, sample_contact())
    messages = event |> EventMessages.list_messages() |> Enum.filter(&(&1.state == :sent))

    details = [
      [dgettext("eventletter", "Date"), period(event.starts_at, event.ends_at, event, context)],
      [dgettext("eventletter", "Place"), present(event.location)],
      [dgettext("eventletter", "Online meeting"), present(event.online_meeting_url)],
      [dgettext("eventletter", "Meeting point"), present(event.meeting_point)],
      [dgettext("eventletter", "Organised by"), present(event.external_organiser)],
      [
        dgettext("eventletter", "Reply by"),
        event.reply_deadline && datetime(event.reply_deadline, context)
      ],
      [dgettext("eventletter", "Places"), event.capacity]
    ]

    message_blocks =
      messages
      |> Enum.reverse()
      |> Enum.flat_map(fn message ->
        [
          heading(message.subject),
          note(
            dgettext("eventletter", "Sent at %{time} to %{count} people",
              time: datetime(message.sent_at, context),
              count: message.sent_count || 0
            )
          ),
          %{type: "text", paragraphs: Text.paragraphs(message.body)}
        ]
      end)

    [{_, replies_rows}, {_, attendance}] = Reports.event(event)

    sections =
      [
        %{
          heading: dgettext("eventletter", "Event"),
          blocks: [
            pairs(details),
            %{type: "text", paragraphs: Text.paragraphs(event.description)}
          ]
        },
        mail_section(dgettext("eventletter", "Invitation email"), %{
          subject: invitation.subject,
          from: sender_name(context, event.sender_id),
          preview: nil,
          paragraphs: invitation.text_body |> without_sample_link() |> Text.paragraphs()
        }),
        section(dgettext("eventletter", "Messages to participants"), message_blocks),
        section(
          dgettext("eventletter", "Emails sent"),
          notifications(Keila.Events.Notification, :event_id, event.id, context)
        ),
        section(dgettext("eventletter", "Replies"), table_with_rows(replies_rows)),
        section(dgettext("eventletter", "Attendance"), table_with_rows(attendance)),
        section(dgettext("eventletter", "History"), history(event, context))
      ]
      |> Enum.reject(&is_nil/1)

    %{
      kind: dgettext("eventletter", "Event"),
      title: event.title,
      meta: [
        [dgettext("eventletter", "Date"), period(event.starts_at, event.ends_at, event, context)]
      ],
      sections: sections,
      files: html_file("invitation.html", without_sample_link(invitation.html_body)),
      attachments:
        event_attachments(event) ++ Enum.flat_map(Enum.reverse(messages), &message_attachments/1)
    }
  end

  defp part(:poll, poll, context) do
    poll = Repo.preload(poll, [:options, :chosen_option])
    {counts, dates} = poll_numbers(Reports.poll(poll))
    # Nobody is invited to an open date poll.
    invitation = dates && Keila.Polls.EmailPreview.content(poll, :invitation, sample_contact())

    chosen =
      poll.chosen_option && chosen_text(poll, context)

    details = [
      [dgettext("eventletter", "Place"), present(poll.location)],
      [dgettext("eventletter", "Online meeting"), present(poll.online_meeting_url)],
      [
        dgettext("eventletter", "Answers until"),
        poll.closes_at && datetime(poll.closes_at, context)
      ],
      [
        if(poll.kind == :date,
          do: dgettext("eventletter", "Fixed date"),
          else: dgettext("eventletter", "Result")
        ),
        chosen
      ]
    ]

    sections =
      [
        %{
          heading: dgettext("eventletter", "Poll"),
          blocks: [
            pairs(details),
            %{type: "text", paragraphs: Text.paragraphs(poll.description)}
          ]
        },
        invitation &&
          mail_section(dgettext("eventletter", "Invitation email"), %{
            subject: invitation.subject,
            from: sender_name(context, poll.sender_id),
            preview: nil,
            paragraphs: invitation.text_body |> without_sample_link() |> Text.paragraphs()
          }),
        section(
          dgettext("eventletter", "Emails sent"),
          notifications(Keila.Polls.Notification, :poll_id, poll.id, context)
        ),
        section(dgettext("eventletter", "Result"), [
          pairs(counts) | if(dates, do: [table(dates)], else: [])
        ])
      ]
      |> Enum.reject(&is_nil/1)

    %{
      kind: dgettext("eventletter", "Poll"),
      title: poll.title,
      meta: [[dgettext("eventletter", "Fixed date"), chosen || "–"]],
      sections: sections,
      files:
        if(invitation,
          do: html_file("invitation.html", without_sample_link(invitation.html_body)),
          else: []
        ),
      attachments: []
    }
  end

  defp part(:dossier, group, context) do
    project_id = context.project.id

    campaigns =
      group
      |> CampaignGroups.list_campaigns()
      |> Enum.map(&Mailings.get_project_campaign(project_id, &1.id))

    events = CampaignGroups.list_events(group)
    polls = CampaignGroups.list_polls(group)

    items =
      Enum.map(campaigns, &part(:email, &1, context)) ++
        Enum.map(events, &part(:event, &1, context)) ++
        Enum.map(polls, &part(:poll, &1, context))

    overview =
      group
      |> Reports.dossier()
      |> Enum.reject(fn {_, rows} -> length(rows) < 2 end)
      |> Enum.map(fn {name, rows} -> section(name, [table(rows)]) end)

    # Each item follows with its own sections under one heading.
    item_sections =
      Enum.map(items, fn item ->
        blocks =
          Enum.flat_map(item.sections, fn section ->
            [heading(section.heading) | Enum.map(section.blocks, &demote/1)]
          end)

        %{heading: "#{item.kind}: #{item.title}", blocks: blocks}
      end)

    %{
      kind: dgettext("eventletter", "Dossier"),
      title: group.name,
      meta: [
        [dgettext("eventletter", "Emails"), length(campaigns)],
        [dgettext("eventletter", "Events"), length(events)],
        [dgettext("eventletter", "Polls"), length(polls)]
      ],
      sections: overview ++ item_sections,
      files: Enum.flat_map(items, & &1.files),
      attachments: Enum.flat_map(items, & &1.attachments)
    }
  end

  # An open date poll has no numbers per date, see `Keila.Exports.Reports.poll/1`.
  defp poll_numbers([{_, counts}, {_, dates}]), do: {counts, dates}
  defp poll_numbers([{_, counts}]), do: {counts, nil}

  # The headings inside an item of a dossier are bold lines.
  defp demote(%{type: "heading", text: text}), do: text([text])
  defp demote(block), do: block

  # --- parts of a document ----------------------------------------------------

  defp section(_heading, []), do: nil
  defp section(heading, blocks), do: %{heading: heading, blocks: blocks}

  defp pairs(rows) do
    rows = for [label, value] <- rows, value not in [nil, ""], do: [label, cell(value)]
    %{type: "pairs", rows: rows}
  end

  defp table([header | rows]),
    do: %{
      type: "table",
      header: Enum.map(header, &cell/1),
      rows: Enum.map(rows, fn row -> Enum.map(row, &cell/1) end)
    }

  defp table_with_rows([_header]), do: []
  defp table_with_rows(rows), do: [table(rows)]

  defp cell(nil), do: "–"
  defp cell(value), do: to_string(value)

  defp heading(text), do: %{type: "heading", text: to_string(text)}
  defp note(text), do: %{type: "note", text: text}
  defp text(paragraphs), do: %{type: "text", paragraphs: paragraphs}

  defp present(value) when value in [nil, ""], do: nil
  defp present(value), do: value

  defp mail_section(heading, mail) do
    head = [
      [dgettext("eventletter", "Subject"), mail.subject],
      [dgettext("eventletter", "From"), mail.from],
      [dgettext("eventletter", "Preview text"), mail.preview]
    ]

    %{
      heading: heading,
      blocks: [
        pairs(head),
        note(
          dgettext(
            "eventletter",
            "The text as written for a sample recipient. The original with its layout is attached to this PDF as an HTML file."
          )
        ),
        text(mail.paragraphs)
      ]
    }
  end

  defp sending([], _context), do: []

  defp sending([row], context) do
    tracked = fn value ->
      if row.tracked?, do: value, else: dgettext("eventletter", "not tracked")
    end

    numbers =
      pairs([
        [dgettext("eventletter", "Recipients"), row.recipients],
        [dgettext("eventletter", "Sent"), row.sent],
        [dgettext("eventletter", "Failed"), row.failed],
        [dgettext("eventletter", "Opened"), tracked.(row.opened)],
        [dgettext("eventletter", "Clicked"), tracked.(row.clicked)],
        [dgettext("eventletter", "Unsubscribed"), row.unsubscribed]
      ])

    resends =
      case row.campaign |> CampaignResends.list() |> Enum.reverse() do
        [] ->
          []

        resends ->
          rows =
            Enum.map(resends, fn resend ->
              [
                datetime(resend.inserted_at, context),
                resend.segment_name,
                resend.recipients_count
              ]
            end)

          header = [
            dgettext("eventletter", "Sent at"),
            dgettext("eventletter", "Segment"),
            dgettext("eventletter", "Recipients")
          ]

          [heading(dgettext("eventletter", "Sent to more recipients")), table([header | rows])]
      end

    links =
      case DossierStats.links([row]) do
        [] ->
          []

        links ->
          header = [
            dgettext("eventletter", "Link"),
            dgettext("eventletter", "Clicks"),
            dgettext("eventletter", "Emails with a click")
          ]

          rows =
            Enum.map(links, fn link ->
              url = link.url || dgettext("eventletter", "Personalised link targets")
              [url, link.clicks, link.emails]
            end)

          [section(dgettext("eventletter", "Links"), [table([header | rows])])]
      end

    [section(dgettext("eventletter", "Sending"), [numbers | resends])] ++ links
  end

  # Emails of an event or a date poll, counted per day and kind.
  defp notifications(schema, key, id, context) do
    rows =
      from(n in schema,
        where: field(n, ^key) == ^id and n.state in [:sent, :failed],
        select: {n.kind, n.state, coalesce(n.sent_at, n.inserted_at)}
      )
      |> Repo.all()
      |> Enum.group_by(fn {kind, _, time} -> {date(time, context), kind} end)
      |> Enum.sort()
      |> Enum.map(fn {{date, kind}, entries} ->
        failed = Enum.count(entries, fn {_, state, _} -> state == :failed end)
        [date, email_kind(kind), length(entries) - failed, failed]
      end)

    case rows do
      [] ->
        []

      rows ->
        header = [
          dgettext("eventletter", "Date"),
          dgettext("eventletter", "Email"),
          dgettext("eventletter", "Sent"),
          dgettext("eventletter", "Failed")
        ]

        [table([header | rows])]
    end
  end

  # Changes of the event itself. Replies of single people are only counted:
  # their times could point to a person.
  @general_actions ~w(event_updated event_cancelled event_archived participants_added
                      invitations_sent updates_sent reminders_sent message_sent
                      attachment_added attachment_removed registration_opened)
  defp history(event, context) do
    {single, general} =
      event
      |> Events.get_audit_entries()
      |> Enum.split_with(&(not is_nil(&1.participant_id) or &1.action not in @general_actions))

    rows =
      general
      |> Enum.reverse()
      |> Enum.map(fn entry ->
        [datetime(entry.inserted_at, context), history_action(entry.action)]
      end)

    table =
      case rows do
        [] ->
          []

        rows ->
          [table([[dgettext("eventletter", "Time"), dgettext("eventletter", "Change")] | rows])]
      end

    case single do
      [] ->
        table

      single ->
        table ++
          [
            note(
              dgettext("eventletter", "Changes of single replies, not listed: %{count}",
                count: length(single)
              )
            )
          ]
    end
  end

  defp history_action("event_updated"), do: dgettext("eventletter", "Event changed")
  defp history_action("event_cancelled"), do: dgettext("eventletter", "Event cancelled")
  defp history_action("event_archived"), do: dgettext("eventletter", "Event archived")
  defp history_action("participants_added"), do: dgettext("eventletter", "People added")
  defp history_action("invitations_sent"), do: dgettext("eventletter", "Invitations sent")
  defp history_action("updates_sent"), do: dgettext("eventletter", "Changes sent")
  defp history_action("reminders_sent"), do: dgettext("eventletter", "Reminders sent")
  defp history_action("message_sent"), do: dgettext("eventletter", "Message sent")
  defp history_action("attachment_added"), do: dgettext("eventletter", "File added")
  defp history_action("attachment_removed"), do: dgettext("eventletter", "File removed")
  defp history_action(other), do: other

  defp email_kind(:invitation), do: dgettext("eventletter", "Invitation")
  defp email_kind(:update), do: dgettext("eventletter", "Change")
  defp email_kind(:cancellation), do: dgettext("eventletter", "Cancellation")
  defp email_kind(:reminder), do: dgettext("eventletter", "Reminder")
  defp email_kind(:manual_reminder), do: dgettext("eventletter", "Reminder")
  defp email_kind(:confirmation), do: dgettext("eventletter", "Confirmation")
  defp email_kind(:message), do: dgettext("eventletter", "Message")
  defp email_kind(:date_fixed), do: dgettext("eventletter", "Date fixed")
  defp email_kind(:date_changed), do: dgettext("eventletter", "Date changed")
  defp email_kind(other), do: to_string(other)

  # The personal link of the invented recipient leads nowhere, so it is left out.
  defp without_sample_link(nil), do: nil

  defp without_sample_link(text) do
    String.replace(
      text,
      ~r{https?://[^\s"'<>]+/preview/[^\s"'<>]+},
      "[#{dgettext("eventletter", "personal link")}]"
    )
  end

  # --- files -------------------------------------------------------------------

  defp html_file(_name, nil), do: []
  defp html_file(name, html), do: [%{name: name, mime: "text/html", data: html}]

  defp campaign_attachments(campaign) do
    campaign
    |> CampaignAttachments.list()
    |> Enum.map(fn file ->
      attachment(file, fn -> CampaignAttachments.get(campaign, file.id) end)
    end)
  end

  defp event_attachments(event) do
    event
    |> Events.get_event_attachments()
    |> Enum.map(fn file ->
      attachment(file, fn -> Events.get_event_attachment(event, file.id) end)
    end)
  end

  defp message_attachments(message) do
    message
    |> EventMessages.files()
    |> Enum.map(fn file ->
      attachment(file, fn -> EventMessages.get_file(message, file.id) end)
    end)
  end

  # The content is read when the document is laid out, once.
  defp attachment(file, fetch) do
    %{
      name: file.filename,
      caption: file.filename,
      size: file.byte_size,
      load: fn -> fetch.().data end
    }
  end

  # --- values ------------------------------------------------------------------

  # Stands for every recipient in the text of an email.
  defp sample_contact do
    %Contact{
      id: "c_id",
      first_name: "[#{dgettext("eventletter", "First name")}]",
      last_name: "[#{dgettext("eventletter", "Last name")}]",
      email: "name@example.org",
      data: %{}
    }
  end

  defp sender_name(_context, nil), do: nil

  defp sender_name(context, sender_id) do
    case Mailings.get_project_sender(context.project.id, sender_id) do
      nil -> nil
      sender -> String.trim("#{sender.from_name} <#{sender.from_email}>")
    end
  end

  defp sent_at(%{sent_at: nil}, _context), do: dgettext("eventletter", "Not sent yet")
  defp sent_at(campaign, context), do: datetime(campaign.sent_at, context)

  defp chosen_text(%{kind: :date, chosen_option: %{all_day: true}} = poll, context),
    do: date(poll.chosen_option.starts_at, %{context | time_zone: poll.time_zone})

  defp chosen_text(%{kind: :date} = poll, context),
    do: datetime(poll.chosen_option.starts_at, context)

  defp chosen_text(poll, _context), do: Keila.Polls.OptionText.text(poll.chosen_option, poll)

  defp period(nil, _ends_at, _event, _context), do: "–"

  defp period(starts_at, ends_at, event, context) do
    # An event keeps its own time zone.
    context = %{context | time_zone: event.time_zone || context.time_zone}

    # The zone is named, as it may differ from the one on the cover page.
    cond do
      event.all_day ->
        date(starts_at, context)

      ends_at ->
        "#{datetime(starts_at, context)} – #{datetime(ends_at, context)} (#{context.time_zone})"

      true ->
        "#{datetime(starts_at, context)} (#{context.time_zone})"
    end
  end

  defp local(%NaiveDateTime{} = time, context),
    do: time |> DateTime.from_naive!("Etc/UTC") |> local(context)

  defp local(time, context) do
    case DateTime.shift_zone(time, context.time_zone) do
      {:ok, local} -> local
      _ -> time
    end
  end

  defp datetime(time, context),
    do: time |> local(context) |> Calendar.strftime("%Y-%m-%d %H:%M")

  defp date(time, context), do: time |> local(context) |> Calendar.strftime("%Y-%m-%d")
end
