# Events

Events are available since version 0.2.1: event types, invitations, personal
reply links, reminders, recurring events and attendance. Open registration
follows in 0.4.0. The design is described in
[ADR 0001](adr/0001-fork-keila-with-in-tree-events.md) and
[ADR 0002](adr/0002-events-module-design.md).

## Reply modes

Each event has one reply mode:

| Mode | Start state | Counted as attending |
|---|---|---|
| Opt-in | pending | Only people who accepted |
| Opt-out | planned | Planned and accepted; people decline if they cannot come |
| Explicit reply | pending | Only people who accepted |
| Open registration | no invitation | Confirmed registrations |
| Information only | no reply | Not applicable |

"Planned" is not a personal acceptance. "Declined" does not unsubscribe anyone
from newsletters.

## Personal reply links

Each invited contact gets a personal link. Opening the link only shows the
event and the current reply; changing the reply needs a click on a button.
Links can be revoked and reissued.

## Deadlines

- The reply deadline and the change deadline can be set as a date or as a
  number of days before the start. With days, the deadline is at the same
  local time as the start and moves when the start moves and the event is
  saved again.
- After the reply deadline, participants can no longer reply through their
  link. Organisers can still enter a reply for them.
- The event page shows both deadlines with the number of days before the
  start.

## Reminders

- Reminders are rules: a number of hours before the start of the event or
  before the reply deadline. A rule can be limited to people who have not
  replied yet.
- Rules can be set on an event type; they are copied into each new event of
  that type and into duplicated events. On the event page, each rule shows
  when it is due and how many people it would currently reach, and it can be
  switched off for that event.
- A job checks the rules every 15 minutes. Reminders go to invited
  participants who have not declined and are still subscribed. Each person
  gets one reminder per rule, even if the event changes later. Moving the
  event moves its reminders. People who were invited only after a rule was
  due do not get that reminder, so it never follows right after the
  invitation.
- Nothing is sent for drafts, cancelled events, or once the start or the
  deadline has passed. A reminder uses the invitation layout with the
  template, signature, files and entry code. See
  [ADR 0006](adr/0006-series-reminders-attendance.md).

## Recurring events

- An event can be repeated with **Repeat** on its page: weekly, monthly on
  the same day, monthly on the same weekday (first to fourth, or last) or
  yearly, every one or more weeks, months or years. The series ends on a
  date, after a number of dates, or not at all.
- The following dates copy the event: content, local start time, duration,
  time zone, deadlines, reminder rules and invitees. They keep the same local
  time across daylight saving time changes.
- Dates are created as drafts up to a horizon (default 90 days) when the
  series is created or changed, and by a daily job. Nothing is sent without a
  click; the series page lists the dates that are ready to send.
- Months without the day (for example the 31st) are left out, and the
  29th of February only occurs in leap years.
- On a date of the series, **Apply to following dates** makes it the
  template for the following dates and changes the following drafts.
  Following dates that already have invitations are only changed when
  chosen; their participants then get an update email.
- **Skip this date** deletes a draft or cancels a date with invitations
  (with a cancellation email). Skipped or deleted dates are not created
  again.
- Changing the rule removes future drafts that no longer match and creates
  the missing dates. Dates with invitations are kept.

## Invitation emails

- Organisers can write their own invitation text (salutation, agenda, closing).
  Date, time and place are added below it and highlighted. Without a text, a
  standard text in the language of the event is used.
- An optional entry code (for example the door code of the room) is shown at
  the end of the emails and on the reply page, only to invited people. It can
  be left out of the emails, and the reply page stops showing it once the
  event has ended.
- PDF files (for example the agenda) are attached to invitations, updates and
  reminders, up to 5 files and 10 MB per event. See
  [ADR 0003](adr/0003-attachments-access-codes-and-polls.md).
- Each message records the files it was created with (table
  `message_attachments`). If a file is deleted before the message is sent, the
  message fails instead of going out without it. The files themselves stay in
  the database and are never reachable under a public URL; this differs from
  ADR 0003, which planned to store them with Keila's uploads.
- Every person receives a separate email; recipients do not see each other.

## Email templates and signature

An event type or an event can use a Keila template of type HTML. The email
content is split into the template's content slots:

| Slot | Content |
|---|---|
| `main` | greeting and introduction, or the organiser's invitation text |
| `infos` | date, time, place, link and entry code |
| `dagesuerdnung` | description (for example the agenda) and the list of files |
| `schluss` | reply button and reply deadline |

Content for a slot that the template does not declare goes into `main`. A
template with only `main` gets the whole email in the usual order.

The template can also use:

- `{{ signatur }}`: a short key set on the event type or event (lowercase
  letters, digits, `-` and `_`), so the template can choose whose signature
  to show, for example `{% if signatur == "anna" %}…{% endif %}`
- `{{ unsubscribe_link }}`: the contact's personal unsubscribe link
- `{{ event.access_code }}`: the entry code, empty when it is left out of
  emails and in cancellations

Organiser text is passed to the template as data and is never evaluated as
Liquid.

With a template, the event content takes font and text colour from the
template. These template assigns set the other colours as `#rrggbb`:
`event_accent_color` (date and frame), `event_link_color`,
`event_button_color` and `event_button_text_color`. Missing or invalid values
fall back to neutral colours.

- Emails and reply pages are available in English, German, French and
  Luxembourgish.

## Attendance

- **Attendance** on the event page opens a list of everyone invited, with the
  people who are expected first. A search field filters it by name.
- Each person can be marked **Present**, **Absent** or **Excused** with one
  tap; tapping the active value clears it. Attendance is kept apart from the
  reply and every change is written to the change history.
- **Print list** opens a printable list with a column for each value, for
  ticking by hand on the day.
- The CSV export has an `attendance` column.

## Current limitations

- Keila has no project roles. The CSV export of participants is therefore
  limited to instance administrators.
- When a contact is deleted, its participant rows stay without personal data
  and are counted as "removed".
