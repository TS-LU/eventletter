# Events

Events are available since version 0.2.1: event types, invitations, personal
reply links, reminders, recurring events and attendance. Places with a waiting
list and open registration since 0.4.1. The design is described in
[ADR 0001](adr/0001-fork-keila-with-in-tree-events.md) and
[ADR 0002](adr/0002-events-module-design.md).

## Event list

**Events** shows an agenda grouped by month: date, title, status, type, place
and the number of expected people. Filters above the list:

- **Period**: upcoming (default), past or all.
- **Type** and **Series**: only the types and series of the project.
- **Status**: draft, invitations sent, cancelled or archived. Archived events
  only appear when this filter is set.
- **Title**: a part of the title.

The filters are part of the address, so a filtered list can be bookmarked.
**Reset filters** shows all events of the period again.

## Event form

The form for a new or an existing event is divided into sections: what and
when, place, description, replies, places and registration, and emails. Links
at the top jump to each section. The entry code is in the section for the
place. **Save** is at the top and at the end of the form.

If saving fails, a line at the top names the sections to check, and the cursor
is in the first field with an error.

## Reply modes

Each event has one reply mode:

| Mode | Start state | Counted as attending |
|---|---|---|
| Opt-in | pending | Only people who accepted |
| Opt-out | planned | Planned and accepted; people decline if they cannot come |
| Explicit reply | pending | Only people who accepted |
| Information only | no reply | Not applicable |

"Planned" is not a personal acceptance. "Declined" does not unsubscribe anyone
from newsletters.

The mode can be changed until invitations are sent. People without a reply then
get the start state of the new mode: after a switch to opt-out they count as
registered.

## Open registration

**Anyone can register through a public page** gives an event a page where
people enter their name and address. They get an email and are registered
after they click **Confirm registration** there. The link holds 48 hours.
The event page shows the address of the page to pass on, for example on the
website or a poster. It is not offered for events that only inform.

- A draft opens its page with **Open the registration** (needs a sender),
  also without any invitation. Sending invitations opens it too.
- The page closes with the reply deadline or the start of the event.
- New addresses become contacts of the project with the name as entered.
  Known contacts keep their data.
- A new contact is marked (`registration_only` in its data) and put into a
  contact group named after the event, and into the group of every further
  event it registers for. An email to all contacts leaves it out; to write to
  these people, choose the group. Delete the field
  `registration_only` of a contact who also wants your other emails.
- Places, guests and the waiting list apply as for invited people. A new event
  with a public page offers three guests unless you enter another number.
- Organisers can remove a registration in the list of participants.
- The form names who is responsible for the data and links your privacy
  policy. Enter both under **Settings**, **Privacy** of the project. The
  registration cannot open before the controller, the supervisory authority
  and the purpose of the organisation are entered; the event page says so
  while something is missing.
- If the organisation has a political, religious, ideological, trade union or
  other special purpose, the form asks for an explicit consent. Everybody who
  gave it can withdraw it on the reply page or with the link in every email of
  the event; then they are signed out and their data are deleted.
- Name, address and the emails to that address are deleted 3 months after the
  event (set another time under **Privacy**; a longer time needs a reason).
  Only the number of participants stays.
- Campaigns do not go to people who only registered. Their contact group can
  be written to until the event has ended.
- To protect against abuse, an address gets at most one confirmation email per
  event and hour, three per hour and five per day in all. A visitor can send
  the form 30 times an hour. Expired registrations are removed every hour.

### What you remain responsible for

See also [operator-duties.md](operator-duties.md). EventLetter makes the careful way the default, but the operator of an instance
is the controller of the data. You still need a record of processing, a
contract with the service that sends your emails and hosts the instance, an
assessment of the risks where your organisation needs one, and your own
privacy policy. If you are outside the European Union and people in the Union
register, the rules may apply to you as well. The texts of the privacy notice
are not legal advice; have them checked for your organisation.

Design: [ADR 0031](adr/0031-open-registration.md),
[ADR 0032](adr/0032-privacy-by-default.md).

## Meeting point and external events

**Meeting point** says where the group meets, for example before an
excursion. **Organised by** names the organiser of an event that is not your
own; together with the link for more information you can use an event to ask
who comes along. Both appear in the emails, on the reply page and in the
calendar entry.

## Online meeting

An event can name the link to an online meeting. Only a complete `https://`
link is accepted. The emails name it, and so does the calendar file; without a
place, the link is the place of the calendar entry. It is not given out for a
cancelled event or to people on the waiting list. The reply page shows it until
two hours after the event has ended, and not for an archived event. The public
registration page and the email that asks to confirm a registration never name
it, so only people who have a place or were invited get the link. EventLetter
does not open the link and does not check where it leads.

## Places, guests and waiting list

- **Maximum number of participants** limits the places. Without it, the event
  takes everyone.
- **Guests each person may bring** (0 to 20) lets people say on their reply
  page how many come with them. Guests take places. They are not contacts. The
  event can ask for their names ([questions](#questions-with-the-reply)).
- **Keep a waiting list.** A reply that finds no place goes on the waiting
  list. Places that become free go to the people waiting, in the order in
  which they joined, until the event starts, and they get an email. Who does
  not fit with their guests waits on, and a smaller group behind them can move
  up.
- Without a waiting list, a full event refuses further acceptances. Either
  way, people who have a place keep it.

Design: [ADR 0030](adr/0030-places-guests-and-waiting-list.md).

## Questions with the reply

In the section **Replies** of the event form you can add up to five questions: a
short text, a choice of one of two to ten options, or yes/no. With **Guests
each person may bring** you can also ask for the names of the guests. Nobody has
to answer. Questions appear on the reply page and on the public registration
page, once the project has complete privacy details (see
[open registration](#open-registration)).

**Health information.** Mark every question about health, for example
allergies (purpose *catering*) or a wheelchair (purpose *access*). The person
then ticks an explicit consent; without the tick nothing is saved. On the reply
page the entry can be deleted at any time, also after the deadlines, and the
reply stays. Do not ask about religion, political opinion, origin, trade union
membership or sex life, and offer neutral choices such as "vegetarian" or "no
pork".

The participant list shows the answers below each name, with numbers per answer
for choices and yes/no questions. CSV and XLSX hold one column per question.
Answers are not sent by email and are not available to AI assistants or the
REST API. A decline, a removed participant or a deleted contact erases them, and
so does removing the question, or changing the text or purpose of a health
question. Switching off the guest names erases them. Health information is erased 7 days after the
event, everything else after the retention period of the project.

## Personal reply links

Each invited contact gets a personal link. Opening the link only shows the
event and the current reply; changing the reply needs a click on a button.
Links can be revoked and reissued.

The reply form is bound to the person it was shown for. If the same browser
opened another person's link for the event in the meantime, an older form
saves nothing and the page asks to choose again. When the contact is deleted,
its link, reply page, calendar file and files stop working. Files of a
cancelled event cannot be downloaded any more.

## Deadlines

- The reply deadline and the change deadline can be set as a date or as a
  number of days before the start. With days, the deadline is at the same
  local time as the start and moves when the start moves and the event is
  saved again.
- After the reply deadline, participants can no longer reply through their
  link; the page shows no reply buttons, only that the deadline has passed.
  Before that, the page names the reply deadline. Organisers can still enter
  a reply for them.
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
  (with a cancellation email). The draft that serves as the template of the
  series is cancelled without email and cannot be deleted. Skipped or deleted
  dates are not created again.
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
- A calendar file (`event.ics`) goes with the invitation, the update, the
  reminder, the confirmation of a registration, the email about a free place
  and the cancellation. All files of an event belong to the same calendar
  entry: an update moves it, a cancellation marks it as cancelled, if the
  calendar app supports this. People on the waiting list get the file only with
  a cancellation. The entry code and the names of participants are never in it.
- Each message records the files it was created with (table
  `message_attachments`). If a file is deleted before the message is sent, the
  message fails instead of going out without it. The files themselves stay in
  the database and are never reachable under a public URL; this differs from
  ADR 0003, which planned to store them with Keila's uploads.
- Every person receives a separate email; recipients do not see each other.

## Event in a newsletter

**Insert an event** above the text of a campaign opens a list of the upcoming
events of the project (at most 50, without archived and cancelled ones). The
chosen event is added to the text: title, date and time with the time zone,
place, meeting point and, if there is one, a button.

- The button leads to the public registration while it is open, otherwise to
  the link with more information. An event with neither gets no button, for
  example because it is only for invited people or still a draft; the list says
  so beforehand. Personal reply links, the entry code and the link of the online
  meeting are never inserted.
- The event goes where the cursor is, or to the end of the text. In the visual
  editor it goes below the selected section, or above the signature and the
  footer.
- The block is in the language of the event unless another one is chosen.
- It is ordinary text afterwards and can be edited. It does **not** change with
  the event. The dialogs for sending and scheduling therefore name inserted
  events that have been changed, cancelled or deleted, that will have started
  at the chosen time or that no longer take registrations. The notes do not
  stop the sending.

## Preview and test email

**Preview email** on the event page shows the invitation, the update and the
reminder exactly as they will be sent, in the language of the event, at
desktop or phone width (ADR 0009).

- The preview uses the name of the first invited contact, or an invented name
  while nobody is invited yet.
- **Send test email to me** sends the selected email to your own address
  only, through the sender of the event, with "[Test]" in front of the
  subject and with the files of the event.
- The reply link in the preview and in test emails does not work, so a test
  can never change a reply. Nobody else receives anything, and no reply or
  outbox entry is changed.

## Check before sending

**Send invitations** and **Send update** open a check page first (ADR 0009):

- how many people get the email, three of their names, the segments they
  were added from, the sender address and the language;
- the date with its weekday, to spot a wrong day;
- checks with a result each: recipients, sender, start in the future,
  deadlines before the start, and a warning when the text mentions an
  attachment but no file is attached;
- a note if the same kind of email was already sent for this event, with date
  and number of people.

Points marked ✗ stop the sending until they are fixed. Warnings can be
confirmed with a checkbox. Sending again is never blocked. The server runs the
same check again when the button is pressed.

## Event page

The page of an event has the title, date and place at the top, then the
buttons and the counters, then five tabs:

- **Overview**: description, deadlines, entry code, invitation text and the
  series.
- **Participants**: the list with search, filters and the email delivery.
- **Messages**: messages to participants and the reminders.
- **Files**: the PDF files sent with the emails.
- **History**: the change history.

One main button follows the state of the event: **Send invitations** for a
draft, **Send update** after a change that was not sent yet, **Remind now**
before the start and **Attendance** after the start. **Edit** and **Add
invitees** stay next to it; everything else (preview, save as template,
duplicate, archive, cancel, delete) is in the **More** menu. Cancelling,
archiving and deleting ask for a confirmation.

The page opens on the participants once invitations were sent, before that
on the overview. Each tab has its own address (`?tab=participants` and so
on), so links and the back button work. The counter **Present** appears
once attendance was taken, the counter **Email did not arrive** when an email
failed.

## Participant list

The counters above the list (for example **Accepted** or **No reply**) filter
the participant list; **Show all** removes the filter. The search field
filters by a part of the name or the email address. The actions of a row
(reply on behalf, new link, remove) are in its **More** menu.

**Remind now** (the main button of a published event before its start, or
next to the list) sends the reminder
email at once to everyone who was invited and has not replied yet. It first
shows the check from "Check before sending" with the number of people, and
the reminder can be previewed there. Nobody gets a second reminder by hand on
the same day (UTC); the planned reminders are not affected. The sending is
listed in the change history.

## Email delivery

The column **Email** shows what happened to the latest email of each
person:

- **Waiting**: the email is still in the outbox.
- **Sent**: the mail server of the sender accepted it. This does not tell
  whether it arrived or was read.
- **Failed**: the mail server refused it, or a bounce was recorded.
- **Did not arrive (marked)**: an organiser marked the person by hand.

When someone tells you that the invitation did not arrive, or a returned
email lands in the sender's mailbox, choose **Email did not arrive** in the
**More** menu of the row and confirm. **Email arrives again** removes the
mark. Both are listed in the change history with the organiser who did it.
The mark does not change the contact in the
newsletter part. Above the list, **… emails did not arrive** shows only
these people, for example to call them.

Returned emails (bounces) that arrive later by email are read if the person who
runs the instance has set up a
[mailbox for them](configuration.md#returned-emails). The person then shows as
**Failed**, up to ten minutes after the report arrived. Every email carries the
header `X-Eventletter-Message` with the id of its message, by which the report
is matched.

## Message to participants

**Message to participants** (next to the heading of a published event)
sends a free message, for example a new place, parking hints, the minutes
or a thank-you:

1. Choose the recipients: everyone who is coming, everyone without a reply,
   everyone who has not declined, or everyone who declined. The form shows
   how many people each group has.
2. Write subject and text, and add a PDF if needed (one file, up to 10 MB).
3. **Save and check** shows the number of people, sample names, sender and
   language, the checks, and the email as it will be sent. **Send test email
   to me** sends it to your own address only.
4. **Send** writes one email per person into the event outbox. A draft can be
   edited or deleted until it is sent; a sent message cannot be changed.

The email starts with a greeting, then your text, the date, time and place
of the event and the file. It has no reply button. Someone who left the
group before the email goes out (for example by declining) does not get it.
Messages are listed on the event page, and each sending is in the change
history with group and number of people.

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
  people who are expected first. A search field filters it by name. The text
  stays while entries are saved; it is kept in the browser tab only and is
  never part of the address. **Still to record** shows the planned people
  without an entry.
- On the day of a published event the start page of the project shows it
  first, with **Record attendance** once people are on its list, and names the
  other events of the day. "Today" is the day in the time zone of the event
  and includes running events of several days and evenings that end after
  midnight. An event without an end lasts until the end of its start day.
- Each person can be marked **Present**, **Absent** or **Excused** with one
  tap; tapping the active value clears it. Attendance is kept apart from the
  reply and every change is written to the change history.
- **Print list** opens a printable list with a column for each value, for
  ticking by hand on the day.
- The CSV export has an `attendance` column. It needs `EXPORTS=full`
  ([configuration](configuration.md)), asks what the list is for and is
  written to the export log.

## Current limitations

- Keila has no project roles. The CSV export of participants is therefore
  limited to instance administrators.
- When a contact is deleted, its participant rows stay without personal data
  and are counted as "removed".
