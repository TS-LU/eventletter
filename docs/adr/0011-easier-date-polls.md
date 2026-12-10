# 0011. Easier date polls

- Status: Accepted
- Date: 2026-12-10

## Context

Date polls (ADR 0007) cover the needed functions: yes, if need be and no per
date, personal links without sign-in, a reminder, the best date and an event
from the chosen date. Using them is harder than it should be:

- **Participants** answer with three small radio buttons per date. Dates they
  do not click stay "not answered", so totals have gaps. There is no way to add
  a short remark. With "show names", the other answers appear as name lists
  below each date. After saving there is only a short message, and nobody
  learns about the fixed date unless they open the page again.
- **Organisers** read the result from two tables: totals with dates as rows,
  and people with numbered columns and a legend. Fixing the date means "Close
  poll", then "Create event", then opening the event and inviting. There is no
  "remind now", no preview or test email, and answers given by phone cannot be
  entered. Creating a poll needs four clicks on three pages before anyone is
  invited, and new date rows appear only after saving.

Events got preview, test email, send check and "remind now" in ADR 0009.
Polls can use the same code.

## Decision

All changes live in `Keila.Polls`, the poll controllers, views and templates,
the `polls` Gettext domain and own migrations (ADR 0008). Strings come in
English, German, French and Luxembourgish.

### Step 1: answering in one tap

- Each date shows a calendar-style heading (weekday, date, time; a month
  heading when the month changes) and three wide buttons: yes, if need be, no,
  each with colour, symbol and text. They stay radio buttons styled with CSS,
  so the page works without JavaScript.
- Dates without a choice are saved as `no`. The save button says before saving
  how many dates will be saved as "no".
- After saving, the page shows the person's answers as a summary and until when
  they can be changed.
- With "show names", desktop shows a grid (dates as columns, people as rows,
  the person's own row first, a totals row, the best date marked). Phones show
  one card per date with the totals and the names on demand.
- The note about the personal link asks people not to forward it instead of
  warning that others could answer.

### Step 2: results and fixing the date

- **One results grid** for organisers: dates as columns with the full date in
  the header, people as rows with coloured cells, totals on top (yes, if need
  be), the best date highlighted and the number of people who have not
  answered. Sort by date or by agreement. Phones show cards per date, sorted by
  agreement. Anonymous polls show totals only.
- **Enter answers for someone.** Organisers can enter or change the answers of
  an invited person, for example after a phone call. The answers are marked
  "entered by an organiser" (column on `poll_participants`), shown in the grid
  and in the CSV export. The person gets no email. Not available in anonymous
  polls.
- **Remark.** Per poll, organisers can allow a remark of at most 200
  characters with the answer. Organisers see it; other participants see it
  only when the poll shows names. The field carries a short note on data
  minimisation.
- **Remind now.** A button sends the existing reminder email to invitees
  without an answer, after a check with the number of people, with the same
  daily dedupe as "remind now" for events.
- **Fix the date in one step.** "Choose this date" in the column header opens
  a confirmation page that lists who can, who can if need be, who cannot and
  who has not answered, with three choices: close the poll (always), inform
  all invitees with a new email kind `date_fixed` that carries an ICS file
  (off by default when an event is created in the same step, otherwise on),
  and create the draft event and open its send check. Nothing is sent before
  the last click. The event invitation goes to all invitees, as today.

### Step 3: creating a poll

- One page in three parts: what (title, place, text), dates, who and until when
  (segments, answer deadline with a default of seven days, reminder on).
- Date rows: "add date", "copy row", "use this time for all rows", the weekday
  next to each date, warnings for duplicate dates and dates in the past, and a
  series helper ("every Tuesday from …, 4 times, 19:30"). A small hook file in
  `assets/js/hooks` does this without reloading; the marked import in
  `assets/js/app.js` is the only change to a Keila file and is listed in
  docs/upstream.md. Without JavaScript the empty rows of today remain.
- Rarely changed settings (time zone, template, signature, language, sender,
  anonymous, show names) are under "More options", pre-filled from the
  project's last poll or event.
- "Preview and invite" leads to the email preview, the test email and the send
  check of ADR 0009, then opens the poll and sends the invitations with one
  click. The states `draft` and `open` stay; the interface calls them "draft"
  and "running".
- Confirmations use `data-confirm` like events instead of inline scripts.

### Step 4: smaller additions

- "Use as new poll" copies texts, settings and invitees without dates and
  answers.
- Poll cards in the list show answered of invited, the deadline and the best
  date so far; drafts come first.
- Choosing a different date after fixing informs the invitees again, unless the
  event invitation has already been sent; then the page points to the event.

## Options not chosen

- **Open link where anyone types a name:** rejected in ADR 0007 (repeated
  votes, no link to members).
- **Limit of participants per date:** turns a date poll into a sign-up list;
  belongs to choice polls (0.6.0).
- **Calendar sync with external providers and video meeting links:** external
  services and personal data for no gain in a club.
- **Switch to turn off "if need be":** not needed; fewer settings.
- **Keep unclicked dates as "not answered":** leaves gaps in the totals and
  differs from what people know from other date polls.

## Consequences

- Organisers can invite, follow up and fix a date without leaving the poll,
  and participants answer with fewer, larger targets.
- Two new columns (`entered_by_organiser`, `remark`) on our poll tables and a
  new notification kind; no change to Keila tables.
- One marked line in `assets/js/app.js`. Everything else stays in our modules.
- Saving unclicked dates as `no` changes the meaning of existing data only for
  answers saved after the release; older gaps stay "not answered".
- Each step ships with tests, Gettext strings in four languages, a changelog
  entry and updates to docs/polls.md, docs/features.md and docs/roadmap.md.
