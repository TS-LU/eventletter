defmodule Keila.Events.Emails do
  @moduledoc """
  Subjects and bodies (HTML and plain text) of event emails.

  The complete email is built here with all organiser and contact content
  escaped. Keila's Liquid renderer only receives the placeholders
  `{{ subject }}` and `{{ body }}`; the finished texts are passed as assigns,
  so organiser text can never inject Liquid or HTML markup.

  Texts use the `events` Gettext domain in the event's language
  (English, German, French or Luxembourgish).
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.Events
  alias Keila.Events.{Attachment, CalendarFile, Event, Ics, Participant}

  @languages ["de", "en", "fr", "lb"]

  @doc "Languages that event emails and reply pages are available in."
  def languages, do: @languages

  defmodule Content do
    @moduledoc false
    defstruct [:subject, :html_body, :html_content, :html_slots, :text_body]
  end

  @slot_names ["main", "infos", "dagesuerdnung", "schluss"]

  @doc """
  Names of the template slots that event emails fill:

  - `main`: greeting and introduction, or the organiser's invitation text
  - `infos`: date, time, place, link and entry code
  - `dagesuerdnung`: description (for example the agenda) and attached files
  - `schluss`: reply button and deadline

  Content for a slot that the template does not declare goes into `main`.
  """
  def slot_names, do: @slot_names

  @doc """
  Builds subject, HTML body and text body for one participant.

  `html_content` is the HTML content without the surrounding document;
  `html_slots` is the same content split by slot (see `slot_names/0`).

  `kind` is an email kind such as `:invitation`, or `{:message, message}`
  for a message to a group of participants (ADR 0009).
  """
  @spec build(atom() | {:message, struct()}, Event.t(), Participant.t(), [Attachment.t()], map()) ::
          %Content{}
  def build(
        kind,
        %Event{} = event,
        %Participant{} = participant,
        attachments \\ [],
        colors \\ %{}
      ) do
    style = style(colors)

    with_event_locale(event, fn ->
      kind
      |> parts(event, participant, attachments)
      |> render_parts(subject(kind, event), style)
    end)
  end

  @doc """
  Renders a list of email parts with the layout of event emails. Used by
  other emails that share this layout, such as the emails of date polls
  (ADR 0007). Besides the parts of event emails, it knows
  `{:box, title, lines}` and `{:button, label, url, note}`.
  """
  @spec render(String.t(), list(), map()) :: %Content{}
  def render(subject, parts, colors \\ %{}),
    do: render_parts(Enum.reject(parts, &is_nil/1), subject, style(colors))

  # messages.subject and contacts_segments.name are varchar(255).
  def short_label(text) when is_binary(text) do
    text |> String.codepoints() |> Enum.take(255) |> Enum.join()
  end

  defp render_parts(parts, subject, style) do
    html_content = html_content(parts, style)

    html_slots =
      parts
      |> Enum.group_by(&slot_of/1)
      |> Map.new(fn {slot, slot_parts} -> {slot, html_content(slot_parts, style)} end)

    %Content{
      subject: short_label(subject),
      html_body: html(html_content),
      html_content: html_content,
      html_slots: html_slots,
      text_body: text(parts)
    }
  end

  @doc """
  Adds the signature and the footer text of the project (ADR 0019) to the end
  of an email. With a Keila HTML template the email stays as it is, because the
  template brings its own closing.
  """
  @spec with_closing(%Content{}, Keila.Projects.Project.id(), struct() | nil) :: %Content{}
  def with_closing(%Content{} = content, project_id, nil) do
    settings = Keila.ProjectSettings.get_or_new(project_id)
    signature = present(settings.signature)
    footer = present(settings.footer_text)
    closing = [signature && {:paragraphs, signature}, footer && {:footer, footer}]

    case Enum.filter(closing, & &1) do
      [] ->
        content

      parts ->
        html_content =
          content.html_content <> Enum.map_join(parts, "\n", &html_part(&1, style(%{})))

        %{
          content
          | html_content: html_content,
            html_body: html(html_content),
            text_body: content.text_body <> "\n" <> text(parts)
        }
    end
  end

  def with_closing(%Content{} = content, _project_id, _template), do: content

  defp present(text) when is_binary(text), do: if(String.trim(text) != "", do: text)
  defp present(_text), do: nil

  @doc "Runs `fun` with the Gettext locale of the event."
  def with_event_locale(%Event{} = event, fun) do
    Gettext.with_locale(KeilaWeb.Gettext.Backend, locale(event), fun)
  end

  @doc "Locale of an event's emails and reply page."
  def locale(%Event{language: lang}) when lang in @languages, do: lang
  def locale(_event), do: "en"

  defp subject(:invitation, event),
    do: dgettext("events", "Invitation: %{title}", title: event.title)

  defp subject(:update, event), do: dgettext("events", "Changed: %{title}", title: event.title)

  defp subject(:cancellation, event),
    do: dgettext("events", "Cancelled: %{title}", title: event.title)

  defp subject(:reminder, event), do: dgettext("events", "Reminder: %{title}", title: event.title)

  defp subject(:promoted, event),
    do: dgettext("events", "You have a place: %{title}", title: event.title)

  defp subject({:message, message}, _event), do: message.subject

  defp subject(:confirmation, event),
    do: dgettext("events", "Your reply: %{title}", title: event.title)

  # The email as a list of parts that are rendered to HTML and plain text.
  # A message to participants (ADR 0009) has the organiser's text, the event
  # box and its own files, but no reply button.
  defp parts({:message, message}, event, participant, attachments) do
    [
      {:paragraphs, greeting(participant)},
      {:paragraphs, message.body},
      {:event, event, online_meeting_url(event, participant)},
      if(attachments != [], do: {:attachments, Enum.map(attachments, & &1.filename)}),
      withdraw_part(participant)
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp parts(kind, event, participant, attachments) do
    # The PDF files do not go with a cancellation, the calendar file does.
    files =
      if(kind != :cancellation, do: Enum.map(attachments, & &1.filename), else: []) ++
        if(CalendarFile.attached?(kind, participant), do: [CalendarFile.filename()], else: [])

    [
      opening(kind, event, participant),
      {:event, event, if(kind != :cancellation, do: online_meeting_url(event, participant))},
      if(event.description, do: {:description, event.description}),
      if(event.external_url, do: {:link, event.external_url}),
      if(files != [], do: {:attachments, files}),
      reply_part(kind, event, participant),
      withdraw_part(participant),
      if(show_access_code?(kind, event), do: {:access_code, event.access_code})
    ]
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
  end

  defp slot_of({:event, _}), do: "infos"
  defp slot_of({:event, _, _}), do: "infos"
  defp slot_of({:link, _}), do: "infos"
  defp slot_of({:box, _title, _lines}), do: "infos"
  defp slot_of({:button, _label, _url, _note}), do: "schluss"
  defp slot_of({:access_code, _}), do: "infos"
  defp slot_of({:attachments, _}), do: "dagesuerdnung"
  defp slot_of({:description, _}), do: "dagesuerdnung"
  defp slot_of({:reply, _, _}), do: "schluss"
  defp slot_of({:withdraw, _}), do: "schluss"
  defp slot_of(_part), do: "main"

  defp show_access_code?(:cancellation, _event), do: false

  defp show_access_code?(_kind, %Event{access_code: code, access_code_in_emails: show?}),
    do: show? != false and is_binary(code) and code != ""

  defp opening(:invitation, %Event{invitation_text: text}, _participant)
       when is_binary(text) and text != "" do
    {:paragraphs, text}
  end

  defp opening(:confirmation, _event, %Participant{state: :waitlisted} = participant) do
    [
      {:paragraphs, greeting(participant)},
      {:paragraphs,
       dgettext(
         "events",
         "All places are taken, so you are on the waiting list. You get an email as soon as a place becomes free for you."
       )}
    ]
  end

  defp opening(kind, event, participant) do
    [{:paragraphs, greeting(participant)}, {:paragraphs, intro(kind, event)}]
  end

  defp greeting(%Participant{contact: %{first_name: name}}) when is_binary(name) and name != "",
    do: dgettext("events", "Hello %{name},", name: name)

  defp greeting(_participant), do: dgettext("events", "Hello,")

  defp intro(:invitation, %Event{reply_mode: :opt_out}),
    do:
      dgettext(
        "events",
        "You are invited and planned as a participant. If you cannot come, please let us know."
      )

  defp intro(:invitation, %Event{reply_mode: :info}),
    do: dgettext("events", "We would like to inform you about the following event.")

  defp intro(:invitation, _event),
    do:
      dgettext(
        "events",
        "You are invited to the following event. Please let us know if you will come."
      )

  defp intro(:update, _event),
    do: dgettext("events", "The following event has changed. Please check the details.")

  defp intro(:cancellation, _event),
    do: dgettext("events", "Unfortunately, the following event has been cancelled.")

  defp intro(:reminder, _event),
    do: dgettext("events", "This is a reminder of the following event.")

  defp intro(:promoted, _event),
    do:
      dgettext(
        "events",
        "A place has become free. You are now registered and no longer on the waiting list."
      )

  defp intro(:confirmation, _event), do: dgettext("events", "Thank you for your reply.")

  # Everybody who gave the explicit consent for special categories of data can
  # take it back from every email (Art. 7(3) GDPR, ADR 0032).
  defp withdraw_part(%{art9_consent_at: %DateTime{}} = participant),
    do: {:withdraw, Events.withdraw_url(participant)}

  defp withdraw_part(_participant), do: nil

  defp reply_part(:cancellation, _event, _participant), do: nil
  defp reply_part(_kind, %Event{reply_mode: :info}, _participant), do: nil

  defp reply_part(_kind, %Event{} = event, participant) do
    deadline =
      if event.reply_deadline,
        do:
          dgettext("events", "Please reply by %{deadline}.",
            deadline: format_datetime(event.reply_deadline, event.time_zone)
          )

    {:reply, deadline, Events.reply_url(participant)}
  end

  # ---------------------------------------------------------------------------
  # HTML
  # ---------------------------------------------------------------------------

  @default_style %{
    wrapper:
      "font-family:Arial,Helvetica,sans-serif;font-size:16px;line-height:1.5;color:#1f2937;",
    accent: "#b91c1c",
    box_background: "#f9fafb",
    link: "#1d4ed8",
    button: "#1d4ed8",
    button_text: "#ffffff"
  }

  @doc """
  Colours for the email content. Without a template, the built-in colours
  are used. With a template, the content inherits font and text colour from
  the template, and these template assigns set the colours (`#rrggbb`):
  `event_accent_color` (date and frame), `event_link_color`,
  `event_button_color` and `event_button_text_color`.
  """
  @spec template_colors(map() | nil) :: map()
  def template_colors(assigns) when is_map(assigns) do
    %{
      template?: true,
      accent: assigns["event_accent_color"],
      link: assigns["event_link_color"],
      button: assigns["event_button_color"],
      button_text: assigns["event_button_text_color"]
    }
  end

  def template_colors(_assigns), do: template_colors(%{})

  defp style(%{template?: true} = colors) do
    pick = fn key, default ->
      value = colors[key]
      if Keila.Themes.Color.valid?(value), do: value, else: default
    end

    %{
      wrapper: "font-size:16px;line-height:1.5;",
      accent: pick.(:accent, "#374151"),
      box_background: "transparent",
      link: pick.(:link, pick.(:accent, "#1d4ed8")),
      button: pick.(:button, pick.(:accent, "#1f2937")),
      button_text: pick.(:button_text, "#ffffff")
    }
  end

  defp style(_colors), do: @default_style

  # The content without the surrounding document. It goes into the
  # `main` slot when the event uses a Keila template.
  defp html_content(parts, style) do
    body = Enum.map_join(parts, "\n", &html_part(&1, style))

    """
    <div style="#{style.wrapper}">
    #{body}
    </div>
    """
  end

  defp html(content) do
    """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><meta name="viewport" content="width=device-width"></head>
    <body style="margin:0;padding:0;background:#ffffff;">
    <div style="max-width:600px;margin:0 auto;padding:24px 16px;">
    #{content}
    </div>
    </body>
    </html>
    """
  end

  defp html_part({:description, text}, style), do: html_part({:paragraphs, text}, style)

  defp html_part({:paragraphs, text}, _style) do
    text
    |> split_paragraphs()
    |> Enum.map_join("\n", fn paragraph ->
      lines = paragraph |> String.split("\n") |> Enum.map_join("<br>", &escape/1)
      ~s(<p style="margin:0 0 16px;">#{lines}</p>)
    end)
  end

  # An event without the link to the online meeting, for emails to people who
  # have not taken part yet, such as the confirmation of a registration.
  defp html_part({:event, event}, style), do: html_part({:event, event, nil}, style)

  defp html_part({:event, event, meeting_url}, style) do
    where =
      if event.location,
        do:
          ~s(<p style="margin:4px 0 0;">#{escape(dgettext("events", "Where:"))} #{escape(event.location)}</p>)

    more =
      Enum.map_join(
        meeting_lines(event),
        &~s(<p style="margin:4px 0 0;">#{escape(&1)}</p>)
      )

    online = if meeting_url, do: online_meeting_html(meeting_url, style)

    zone =
      if note = event_time_zone_note(event),
        do: ~s(<p style="margin:4px 0 0;font-size:14px;">#{escape(note)}</p>)

    """
    <div style="margin:8px 0 24px;padding:16px;border-left:4px solid #{style.accent};background:#{style.box_background};">
    <p style="margin:0 0 4px;font-weight:bold;">#{escape(event.title)}</p>
    <p style="margin:0;font-size:20px;font-weight:bold;color:#{style.accent};">#{escape(format_when(event))}</p>
    #{zone}#{where}#{online}#{more}
    </div>
    """
  end

  defp html_part({:box, title, lines}, style) do
    items =
      Enum.map_join(lines, "\n", fn
        {:online_meeting, url} -> online_meeting_html(url, style)
        line -> ~s(<p style="margin:4px 0 0;">#{escape(line)}</p>)
      end)

    """
    <div style="margin:8px 0 24px;padding:16px;border-left:4px solid #{style.accent};background:#{style.box_background};">
    <p style="margin:0 0 4px;font-weight:bold;">#{escape(title)}</p>
    #{items}
    </div>
    """
  end

  defp html_part({:button, label, url, note}, style) do
    note_html =
      if note,
        do: ~s(<p style="margin:0 0 16px;font-size:13px;color:#6b7280;">#{escape(note)}</p>)

    """
    <p style="margin:0 0 12px;">
    <a href="#{escape(url)}" style="display:inline-block;padding:12px 20px;background:#{style.button};color:#{style.button_text};text-decoration:none;border-radius:4px;font-weight:bold;">#{escape(label)}</a>
    </p>
    #{note_html}
    """
  end

  defp html_part({:link, url}, style) do
    ~s(<p style="margin:0 0 16px;"><a href="#{escape(url)}" style="color:#{style.link};">#{escape(url)}</a></p>)
  end

  defp html_part({:attachments, filenames}, _style) do
    items = Enum.map_join(filenames, "", &"<li>#{escape(&1)}</li>")

    ~s(<p style="margin:0 0 4px;">#{escape(dgettext("events", "Attached:"))}</p><ul style="margin:0 0 16px;">#{items}</ul>)
  end

  defp html_part({:reply, deadline, url}, style) do
    deadline_html =
      if deadline, do: ~s(<p style="margin:0 0 12px;font-weight:bold;">#{escape(deadline)}</p>)

    """
    #{deadline_html}
    <p style="margin:0 0 12px;">
    <a href="#{escape(url)}" style="display:inline-block;padding:12px 20px;background:#{style.button};color:#{style.button_text};text-decoration:none;border-radius:4px;font-weight:bold;">#{escape(dgettext("events", "Reply"))}</a>
    </p>
    <p style="margin:0 0 16px;font-size:13px;color:#6b7280;">#{escape(dgettext("events", "This link is personal. Anyone who has it can reply on your behalf."))}</p>
    """
  end

  defp html_part({:withdraw, url}, _style) do
    ~s(<p style="margin:0 0 16px;font-size:13px;color:#6b7280;">#{escape(dgettext("events", "You can withdraw your consent at any time. Then you are signed out of this event and your data are deleted."))} <a href="#{escape(url)}">#{escape(dgettext("events", "Withdraw consent and sign out"))}</a></p>)
  end

  defp html_part({:footer, footer}, _style) do
    ~s(<p style="margin:24px 0 0;font-size:12px;color:#6b7280;">#{escape(footer)}</p>)
  end

  defp html_part({:access_code, code}, _style) do
    """
    <div style="margin:24px 0 0;padding-top:16px;border-top:2px dotted #9ca3af;">
    <p style="margin:0;font-size:20px;font-weight:bold;">#{escape(dgettext("events", "Entry code:"))} #{escape(code)}</p>
    </div>
    """
  end

  @doc """
  The link to the online meeting that `participant` may get, or `nil`. It is
  not given out for a cancelled event, to people on the waiting list or to
  people the organiser removed.
  """
  @spec online_meeting_url(Event.t(), Participant.t()) :: String.t() | nil
  def online_meeting_url(_event, %{state: state})
      when state in [:waitlisted, :cancelled_by_organiser],
      do: nil

  def online_meeting_url(event, _participant),
    do: if(not Ics.cancelled?(event), do: event.online_meeting_url)

  @doc "The line that names the online meeting, in the current locale."
  @spec online_meeting_line(String.t()) :: String.t()
  def online_meeting_line(url), do: dgettext("events", "Online meeting:") <> " " <> url

  # A long link breaks instead of widening the email on a phone.
  defp online_meeting_html(url, style) do
    ~s(<p style="margin:4px 0 0;word-break:break-all;">#{escape(dgettext("events", "Online meeting:"))} <a href="#{escape(url)}" style="color:#{style.link};">#{escape(url)}</a></p>)
  end

  @doc "Meeting point and external organiser, as lines in the current locale."
  def meeting_lines(%Event{} = event) do
    [
      if(event.meeting_point,
        do: dgettext("events", "Meeting point:") <> " " <> event.meeting_point
      ),
      if(event.external_organiser,
        do: dgettext("events", "Organised by:") <> " " <> event.external_organiser
      )
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  # ---------------------------------------------------------------------------
  # Plain text
  # ---------------------------------------------------------------------------

  defp text(parts), do: Enum.map_join(parts, "\n\n", &text_part/1) <> "\n"

  defp text_part({:description, text}), do: text_part({:paragraphs, text})
  defp text_part({:paragraphs, text}), do: text |> split_paragraphs() |> Enum.join("\n\n")

  defp text_part({:event, event}), do: text_part({:event, event, nil})

  defp text_part({:event, event, meeting_url}) do
    [
      event.title,
      ">> " <> format_when(event),
      event_time_zone_note(event),
      if(event.location, do: dgettext("events", "Where:") <> " " <> event.location),
      if(meeting_url, do: online_meeting_line(meeting_url)),
      meeting_lines(event)
    ]
    |> List.flatten()
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
  end

  defp text_part({:link, url}), do: url

  defp text_part({:box, title, lines}) do
    items =
      Enum.map(lines, fn
        {:online_meeting, url} -> "- " <> online_meeting_line(url)
        line -> "- " <> line
      end)

    Enum.join([title | items], "\n")
  end

  defp text_part({:button, label, url, note}) do
    [label <> ":", url, note && "", note]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
  end

  defp text_part({:attachments, filenames}) do
    Enum.join([dgettext("events", "Attached:") | Enum.map(filenames, &("- " <> &1))], "\n")
  end

  defp text_part({:reply, deadline, url}) do
    [
      deadline,
      dgettext("events", "Reply or change your reply here:"),
      url,
      "",
      dgettext("events", "This link is personal. Anyone who has it can reply on your behalf.")
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n")
  end

  defp text_part({:withdraw, url}) do
    [
      dgettext(
        "events",
        "You can withdraw your consent at any time. Then you are signed out of this event and your data are deleted."
      ),
      dgettext("events", "Withdraw consent and sign out:"),
      url
    ]
    |> Enum.join("\n")
  end

  defp text_part({:footer, footer}), do: "-- \n" <> footer

  defp text_part({:access_code, code}) do
    "........................................\n" <>
      dgettext("events", "Entry code:") <> " " <> code
  end

  defp split_paragraphs(text) do
    text
    |> String.replace("\r\n", "\n")
    |> String.trim()
    |> String.split(~r/\n\s*\n/)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  # ---------------------------------------------------------------------------
  # Dates
  # ---------------------------------------------------------------------------

  @doc """
  Formats the start (and end) of an event in its time zone and in the
  current Gettext locale, with the day of the week.
  """
  @spec format_when(Event.t()) :: String.t()
  def format_when(%Event{} = event),
    do: format_span(event.starts_at, event.ends_at, event.all_day, event.time_zone)

  @doc """
  Formats a start and optional end (UTC) in the time zone `tz` and in the
  current Gettext locale, with the day of the week. Also used for the
  options of date polls.
  """
  @spec format_span(DateTime.t(), DateTime.t() | nil, boolean(), String.t()) :: String.t()
  def format_span(starts_at, ends_at, all_day, tz) do
    starts = shift(starts_at, tz)
    ends = ends_at && shift(ends_at, tz)

    cond do
      all_day and (is_nil(ends) or same_day?(starts, ends)) ->
        format_day(starts)

      all_day ->
        format_day(starts) <> " – " <> format_day(ends)

      is_nil(ends) ->
        format_day(starts) <> ", " <> format_time(starts)

      same_day?(starts, ends) ->
        format_day(starts) <> ", " <> format_time(starts) <> " – " <> format_time(ends)

      true ->
        format_day(starts) <>
          ", " <> format_time(starts) <> " – " <> format_day(ends) <> ", " <> format_time(ends)
    end
  end

  @doc "Formats a UTC datetime as date and time in the given time zone."
  @spec format_datetime(DateTime.t(), String.t()) :: String.t()
  def format_datetime(datetime, tz) do
    local = shift(datetime, tz)
    format_day(local) <> ", " <> format_time(local)
  end

  @doc """
  The line that names the time zone of the times shown for an event, or `nil`
  when no time of day is shown (an all-day event without a reply deadline).
  """
  @spec event_time_zone_note(Event.t()) :: String.t() | nil
  def event_time_zone_note(%Event{} = event) do
    times = if event.all_day, do: [], else: [event.starts_at, event.ends_at]
    time_zone_note([event.reply_deadline | times], event.time_zone)
  end

  @doc """
  Names the time zone `tz` with its offset from UTC on the dates shown. `nil`
  values are ignored; `nil` is returned when nothing is left.
  """
  @spec time_zone_note([DateTime.t() | nil], String.t()) :: String.t() | nil
  def time_zone_note(datetimes, tz) do
    case Enum.reject(datetimes, &is_nil/1) do
      [] ->
        nil

      _datetimes when tz in ["Etc/UTC", "UTC"] ->
        dgettext("events", "All times are in UTC.")

      datetimes ->
        offsets =
          datetimes
          |> Enum.map(&utc_offset(shift(&1, tz)))
          |> Enum.uniq()
          |> Enum.sort()
          |> Enum.map_join(" / ", &format_offset/1)

        dgettext("events", "All times are local time in %{zone} (%{offset}).",
          zone: tz |> String.split("/") |> List.last() |> String.replace("_", " "),
          offset: offsets
        )
    end
  end

  defp utc_offset(datetime), do: datetime.utc_offset + datetime.std_offset

  defp format_offset(seconds) do
    sign = if seconds < 0, do: "−", else: "+"
    minutes = div(abs(seconds), 60)

    rest =
      case rem(minutes, 60) do
        0 -> ""
        rest -> ":" <> String.pad_leading(to_string(rest), 2, "0")
      end

    "UTC" <> sign <> to_string(div(minutes, 60)) <> rest
  end

  defp same_day?(a, b), do: Date.compare(DateTime.to_date(a), DateTime.to_date(b)) == :eq

  defp shift(datetime, tz) do
    case DateTime.shift_zone(datetime, tz) do
      {:ok, local} -> local
      _ -> datetime
    end
  end

  defp format_day(datetime) do
    weekday(Date.day_of_week(datetime)) <> ", " <> Calendar.strftime(datetime, "%d.%m.%Y")
  end

  defp format_time(datetime), do: Calendar.strftime(datetime, "%H:%M")

  defp weekday(1), do: dgettext("events", "Monday")
  defp weekday(2), do: dgettext("events", "Tuesday")
  defp weekday(3), do: dgettext("events", "Wednesday")
  defp weekday(4), do: dgettext("events", "Thursday")
  defp weekday(5), do: dgettext("events", "Friday")
  defp weekday(6), do: dgettext("events", "Saturday")
  defp weekday(7), do: dgettext("events", "Sunday")
end
