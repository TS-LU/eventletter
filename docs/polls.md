# Polls

Polls ask invited contacts a question. There are four kinds:

| Kind | The options | How people answer |
|---|---|---|
| **Date poll** | up to 20 dates | **Yes**, **If need be** (can be switched off) or **No** for each date |
| **Vote** | yes, no and abstain | one of the three |
| **Choice** | up to 20 texts | one or several, as the organisers set it |
| **Helper list** | up to 20 tasks or shifts with a time and a number of places | sign up for tasks and sign off again |

The kind is chosen when the poll is created. Invitations, personal links,
reminders, closing and archiving work the same for all four. The design is
described in [ADR 0007](adr/0007-date-polls.md) and
[ADR 0029](adr/0029-votes-choices-and-helper-lists.md).

## Votes, choices and helper lists

- **Vote.** People see the question and three large buttons. A vote is an
  opinion poll. It is only binding where the statutes of your organisation
  allow online votes, and the form and the answer page say so.
- **Choice.** Set **Choices per person** to limit how many options a person
  can take. Empty means no limit, 1 makes it a single choice.
- **Places.** Each option of a choice or a helper list can have a number of
  places. A full option cannot be chosen any more. People who already have a
  place keep it, and signing off frees it. Not in
  [anonymous polls](#anonymous-polls).
- **Hide the results until the poll is closed.** Participants see no counts
  and no names while the poll is open. With limited places they still see when
  an option is full.
- **Helper lists.** Each task or shift has a time and a number of places.
  Helper lists are never anonymous. **Print list** on the poll page opens a
  page with all shifts, the names and a line for each free place. With
  **Belongs to the event** a list is linked to an event, and the event page
  shows the link.
- **Reminder to helpers.** With reminders on, everyone who signed up gets an
  email on the day before the shift, from 9:00 in the time zone of the list,
  also when the list is already closed. It is one email per day with all
  shifts of that day. People who sign up on the day of the shift get none.
- **Results.** The poll page shows a bar per option with the number of answers
  and, unless the poll is anonymous, the names.

The rest of this page describes date polls. Where it speaks of dates, the
same applies to the options of the other kinds, except for fixing the date,
the calendar file and creating an event, which only date polls have.

## Online meeting

A poll can name the link to an online meeting, only as a complete `https://`
link. The invitation, the reminders and the email with the fixed date name it,
and so does the calendar file. The answer page shows it until two hours after
the fixed date has ended, and not for an archived poll. The event created from
the chosen date takes it over.

## The form

Options, tasks and helper shifts can be sorted by dragging the handle, or with
the arrow keys. For a choice, **Limit the places** shows a number of places for
each option. The dates of a date poll can be picked in a calendar, and a time
chip sets the time for all chosen days. Next to the form, or behind the
**Preview** tab on small screens, a preview shows what invitees will see. The
form also works without JavaScript, then with plain fields.

## In four steps

1. **Create the poll.** Menu **Polls**, **New poll**, **Date poll**. One page in
   three parts: what (title, place, text), the dates, and who and until when
   (segments to invite, the closing time, seven days ahead by default, and
   the reminder). Sender, language, time zone, template and signature are
   under **More options** and taken over from the project's last poll or
   event.
2. **Preview and invite.** **Preview and invite** shows the invitation as
   on a computer and on a phone, sends you a test email and checks the poll
   before sending. **Start the poll and invite … people** opens the poll and
   sends the invitations with one click. Everyone gets an email with a
   personal link. If the poll has a closing time, people who have not
   answered get one reminder 48 hours before it.
3. **Watch the results.** The poll page shows the totals per date and the
   best dates, and who has answered. **Remind … people now** sends a
   reminder to everyone who has not answered yet. Admins can download the
   results as CSV.
4. **Fix the date.** **Choose this date** above the date in the results.
   The confirmation page shows who can come, closes the poll and, as you
   choose, creates the draft event and tells all invitees the date by email
   with a calendar file. Check the draft event and send its invitations from
   the event page.

## Polls and dates

- A poll has a title, a description, an optional location, a time zone and
  a language (English, German, French or Luxembourgish, like events).
- Each proposed date has a start time and an optional end time, or covers a
  whole day. Dates are shown in the poll's time zone, and the answer page and the
  emails name it with its offset from UTC.
- A poll is a draft until it is opened. Open polls accept answers until they
  are closed or their closing time has passed. Closing can record the chosen
  date.

## Personal answer links

- Every invited contact gets a personal link `/p/<id>/<version>/<signature>`.
  The signature is an HMAC with a key derived from `SECRET_KEY_BASE`, built
  with the same code as the reply links of events, so links cannot be guessed.
- Opening the link only shows the page. Answers are saved with a button
  (`POST` with CSRF protection), so mail scanners that open links cannot
  answer. The link opens a session for two hours.
- Answers can be changed until the poll closes. A link can be revoked; the
  person then needs a new one.
- The same rate limits as for event links apply.

## Invitations and reminders

- Once a poll is open, **Send invitation to … people** on the poll page sends
  the invitation to every invitee who has not been invited yet. Contacts
  added later get their own invitation with the next click; nobody gets the
  invitation twice. The list of invitees shows who is not invited yet.
- The poll needs a sender. The emails use the poll's language (English,
  German, French or Luxembourgish), its template and signature, and the same
  layout as event emails: a greeting, the description, a box with the place,
  the dates and the closing time, and a button to the personal answer page.
- With **Remind people who have not answered** (on by default) and a closing
  time, one reminder goes out 48 hours before closing to everyone who was
  invited before that time and has not answered. People who answer in the
  meantime are skipped.
- **Remind … people now** on the poll page sends the reminder at once to
  everyone who was invited and has not answered yet. The page asks before
  sending. A person gets at most one such reminder per day.
- When the date is fixed with **Tell all … invited people the date**, every
  invited person gets an email with the date and the place and a calendar
  file (`date.ics`) to add it to their calendar. If the date is changed
  later and the email is sent again, people who got the old date receive an
  email that the date has changed, and the calendar file moves the entry in
  their calendar. Emails for the old date that are still waiting in the
  outbox are skipped.
- The emails go through an outbox like event emails, with the sender's rate
  limits, one email per person and no email to unsubscribed contacts.
- Under each name in the results, **Email** shows the status of the latest
  email to that person (waiting, sent, failed or marked by hand), as
  described in [events.md](events.md#email-delivery). The envelope button in
  the row marks that the email did not arrive, or removes the mark, after a
  confirmation. Polls have no change history: the mark keeps when and by
  whom it was set, and removing it leaves no trace. **… emails did not
  arrive** above the grid shows only these people.

## Email about new answers

A poll can tell the organisers about new answers. It is off unless **Email
the organisers about new answers** is ticked in the poll form, below the
reminder. The poll page then says so while the poll is a draft or open. The
switch applies to all organisers. Editors can set it while the poll is a
draft, afterwards only *responsible* members.

- The email goes to the members of the project with the role *responsible*
  (see [roles.md](roles.md)) who have confirmed their account.
- It comes at most once an hour for each poll. The first one follows within
  about five minutes of an answer; later answers are collected for the next one.
- It names the poll, how many people answered or changed an answer since the
  last email, and how many on the list have answered. It names no participant.
  A button opens the poll.
- For an anonymous poll it only says that there are new answers, with no number
  of any kind, because numbers would let an organiser work out single answers.
- Answers that an organiser enters for somebody do not count.
- It is a system email of the instance in the language of the member, so it
  needs no sender of the project. While sending is held, the answers are kept
  and reported after the release. An email that was already waiting when
  sending was held goes out after the release too, so the next one can follow
  it sooner than an hour later.

## What participants see

- The dates are listed like a calendar: a heading for each month, and for
  each date the day, weekday, date and time.
- Each date has three wide buttons: **yes**, **if need be** and **no** (two
  without [“If need be”](#without-if-need-be)), each
  with its own colour and symbol. The page works without JavaScript.
- A bar with the save button says how many dates are answered ("3 of 8 dates
  answered"). Once a date has an answer, it stays at the bottom of the screen,
  except on very low screens. Saving stores the dates without an answer as
  **no**, so the totals have no gaps.
- After saving, the page shows the person's own answers and until when they
  can be changed, the totals per date (yes, if need be, no) and the best
  dates so far: most yes, then most yes and if need be. In an anonymous poll,
  totals and best dates appear only as described under
  [Anonymous polls](#anonymous-polls).
- Names of other people are only shown when the organisers choose
  "show names" for the poll. On a computer they appear in a grid with the
  dates as columns, the person's own row first and a row with the totals; on
  a phone each date has a **Show names** link.
- The page asks people not to forward their personal link.
- The form is bound to the person and to the dates it showed. Only these
  dates are saved as "No" when left empty; a date added later stays
  unanswered. If a shown date was moved or deleted, or the same browser
  opened another person's link in the meantime, nothing is saved and the
  page asks to check the answers again.
- When the contact is deleted, its personal link stops working.

## Why a date is the best

The best date is the one with the most yes, then the one with the most yes and
if need be. As long as no date is chosen, the poll page names it above the
results, with its numbers and what decided:

- It has more yes than the next best date.
- It has as many yes, but more "if need be".
- No date has a yes, and it has the most "if need be".
- Several dates are equally good. Then all of them are named, and the form for
  closing the poll selects none of them.

On the page for choosing a date, the same sentence stands below the numbers. If
another date is better, the page names it with the difference. You can still
choose any date.

In an anonymous poll, this appears together with the numbers (see
[Anonymous polls](#anonymous-polls)) and only when at least two dates have
numbers, or when the poll has a single date. If only one of several dates has
numbers, no date is called the best one, highlighted or selected in advance. If
dates without numbers were left out, the page says so.

## Without “If need be”

**Offer “If need be” as an answer**, below the dates in the form, is on for
every new date poll. Switched off, people answer only yes or no, and "if need
be" is missing everywhere: on the answer page, in answers entered by
organisers, in the results, when the date is chosen and in the downloads. The
best date is then the one with the most yes.

The setting can be changed, also while the poll runs, until the first person
has answered. After that it is fixed in both directions, because everybody
should have had the same answers to choose from. If somebody sends "if need be"
from a page opened before it was switched off, nothing is saved: the page keeps
the other choices and marks the dates to choose again; it can only be sent
once these have an answer. **Use as new poll** takes the setting over.

## Anonymous polls

In an anonymous poll, the system records that a person answered, but the
answers carry no link to the person. Instead they carry a ballot key, an
HMAC of the participant with the instance secret, which lets the person change
their own answers through their link. Anonymity can only be changed while the
poll is a draft.

**The counts appear only after the poll is closed, and only from three answers
on.** This holds for the poll page, the answer page, the list of polls, the
downloads, the archive PDF and the project export, for organisers and invited
people alike. Numbers that move while a poll runs, next to the list of who has
answered, would tell what a person answered. A passed deadline alone does not
show them: an organiser closes the poll, and a closed poll cannot be opened
again. With fewer than three answers the counts stay hidden for good. While the
poll runs, organisers cannot choose a date from the poll page; after closing
they can, also when the counts stay hidden.

The same minimum holds for each option. A date that was added after answers
came in and that fewer than three people have answered shows no numbers. In a
vote or a choice the numbers add up to the number of people, so one such option
keeps all of them hidden. Once someone has answered an anonymous choice, no
option can be added to it.

Three answers are no guarantee: when everybody answered the same, the result
says what each of them answered.

**Anonymous polls take no limit of places.** An option is shown as **Full** as
soon as it is, also while the poll runs, and next to the list of who has
answered that tells what a person chose. A poll that got a limit before version
0.5.8 keeps it: the limit can only be removed, and the answer page and the form
say what it can reveal. A draft with such a limit cannot be opened before the
limit is removed. A copy made with **Use as new poll** has no limits.

So that the database alone does not tell who answered what:

- The stored answers carry no time of their own. Each answer writes all answers
  of the poll anew in random order.
- The stored emails of the poll do not contain the personal link. It is added
  when the email is sent.
- The log of the application does not contain the personal link of any poll,
  nor what was sent with an answer page.

This protects against reading the database. It does not protect against the
people who run the server: with the instance secret they can work out which
answers are whose. Several copies of the database taken while a poll runs, or
copies and logs from before version 0.5.8, can also show it. A web server in
front of the application may write the personal links to its own log.

## Screens for organisers

The menu entry **Polls** lists the current polls, drafts first;
archived polls are on a second tab. Each card shows how many of the invited
people answered, the closing time, and the best date so far or the chosen
date (in an anonymous poll, no best date until the counts appear).

- **Create and edit.** The form has three parts: what, dates, and who and
  until when; rarely changed settings are under **More options**. Each date
  row has a day, a start time and an optional end time; without a start time
  the date covers the whole day. The weekday shows next to the day.
  **Add date**, **Copy row**, **Use this time for all rows** and **Remove**
  change the rows without reloading, and a warning appears for a date that
  is listed twice or lies in the past. **Add a series of dates** fills in
  rows such as "every Tuesday from 3 March, 4 times, 19:30". Without
  JavaScript the form shows a few empty rows instead; clearing the day of a
  row removes that date. Dates that are kept keep their answers. Once a date
  has answers, its day and time cannot be changed, because the answers were
  given for that time; the row says so. Add a new date instead and remove
  the old one if it no longer fits. Closed and archived polls cannot be
  edited.
- **Preview and invite.** Shows the invitation and the reminder for the
  first invitee (or an invented person), as on a computer and on a phone,
  and sends a test email to you. The check lists how many people get the
  invitation and what prevents sending (no dates, no sender, nobody to
  invite, closing time passed), with notes on dates in the past, a missing
  closing time and unsubscribed invitees. The answer link in previews and
  test emails does not work. The interface calls an open poll "running".
- **Invitees.** Contacts are added from one or more segments, with a preview
  like for events. People who have not answered can be removed again.
- **Results.** One grid with the dates as columns and the invited people as
  rows. The rows **Yes** and **If need be** at the top hold the totals, the
  best dates are highlighted, and a line above the grid says how many people
  have not answered yet. Above the grid, the page names the best date and
  [why it is the best](#why-a-date-is-the-best). The dates can be sorted by date or by agreement. On
  a phone, each date is a card with its totals, sorted by agreement, and a
  **Show names** link. In anonymous polls, the rows only say whether a person
  has answered.
- **Enter answers for someone.** The pencil in a person's row opens their
  answers, for example after a phone call. Dates without a choice are saved
  as **no**. The answers are marked "entered by an organiser" in the grid
  and in the CSV export, and the person gets no email. When the person later
  answers through their link, the mark goes away. Not available in anonymous
  polls.
- **Remarks.** With **People can add a short remark**, participants can add
  up to 200 characters to their answers, for example "only after 8 pm".
  Organisers see the remark under the name; other participants see it only
  when the poll shows names. The field asks people to write only what the
  organisers need to know. Not available in anonymous polls.
- **Fix the date.** **Choose this date** above each date in the grid (on a
  phone, on each card) opens a confirmation page. It lists who can come, who
  can come if need be, who cannot and who has not answered (in anonymous
  polls only the numbers). The poll is always closed. Two choices are
  offered: **Create the draft event and open it** (on when the poll has no
  event yet) and **Tell all … invited people the date by email** (off when
  the event is created, because its invitation tells the date too; needs a
  sender). Nothing is sent before the button is clicked. A closed poll can
  get a different date the same way: the page shows the earlier date, the
  email is on by default, and a draft event made from the poll moves to the
  new date. Once the invitation of that event has gone out, the page points
  to the event instead, where the date is changed and the invited people
  are told. Closing, creating or moving the event and queuing the emails
  happen together: if one step fails, nothing is changed. If two organisers
  fix the date at the same time, only one event is created.
- **Close.** Choose a date and close the poll. A closed poll can still get a
  different chosen date; nobody can answer any more.
- **Create the event.** From a closed poll with a chosen date, one click
  creates a draft event with the poll's title, description, location, time
  zone, language, sender, template and signature, the time of the chosen date
  and all invited contacts. Nothing is sent: check the event and send the
  invitations from there. The poll then links to the event.
- **Archive and delete.** Closed polls can be archived. Drafts can be deleted.
- **Use as new poll.** Running, closed and archived polls can be copied into
  a new draft for the next round: title, description, location, settings and
  the invited people are taken over, the dates and answers are not. The
  draft opens in the form, with answers until seven days from now.

## CSV export

Instance admins see **Download CSV** next to the results when the project
exports lists of people (`EXPORTS=full`, see
[configuration](configuration.md)). They choose what the list is for, and the
download is written to the export log. The file has one
row per invited contact with email, first and last name, the time of the
invitation and of the answer, whether an organiser entered the answers
(`true` or `false`), the remark, and one column per date (local date and time
in the poll's time zone) with `yes`, `maybe`, `no` or empty. Three rows at
the end (`total_yes`, `total_maybe`, `total_no`) hold the totals per date;
without [“If need be”](#without-if-need-be), `total_maybe` is missing.
In an anonymous poll, the rows of people have no answers, only the totals.
Values that start like a spreadsheet formula are prefixed with `'`.
