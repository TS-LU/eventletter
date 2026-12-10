# 0006. Series, reminders and attendance (0.3.0)

- Status: Accepted
- Date: 2026-12-10

## Context

ADR 0002 designs recurrence, reminders and attendance in outline. Since 0.2.0
the deadlines are enforced on the reply page and the ICS file is a download
there, event types carry a deadline offset, and attachments exist. This record
fixes the details that are still open, so that 0.3.0 can be built in small
pull requests.

## Decision

### Reminders (PR 1)

- Table `event_reminder_rules`: event type or event, `kind` (`before_event`,
  `before_deadline`), `offset_hours`, optional `only_open` (only participants
  without a reply). Rules of a type are copied into the event.
- A cron job (every 15 minutes) writes `reminder` notifications into the
  outbox for rules that are due. The dedupe key `reminder:<rule>:<participant>`
  makes repeats safe. Nothing is sent for draft, cancelled or closed events.
- A reminder uses the invitation layout (template, signature, entry code,
  PDF attachments) with a short own text. It is only sent to participants
  who qualify at sending time (not removed, not unsubscribed, reply state
  matches `only_open`).
- Organisers see the planned reminders with date and number of recipients,
  and can switch a rule off for one event.

### Reply and change deadlines (PR 1)

- The editor offers them as "days before the event" in addition to a date, and
  the event page shows them. Enforcement stays as in 0.2.0.
- Organisers can still enter a reply for a participant after the deadline
  (`replied_by: organiser`).

### Series (PR 2)

- Tables as in ADR 0002 (`event_series`). Rules: weekly, monthly by day,
  monthly by n-th weekday (including last), yearly; end by date or count.
- A daily cron job creates occurrences up to the horizon (default 90 days).
  `(series_id, occurrence_date)` is unique, so the job can run again at any time.
- New occurrences are drafts and nothing is sent without a click. Organisers
  get a list "to send" per series.
- Local time and time zone are stored, UTC is computed per occurrence.
- Editing a series changes future occurrences that have no invitations yet.
  For others the organiser chooses: leave, or change with an update email.
- Skipping or moving one occurrence creates an exception on the series; a
  cancelled occurrence is not recreated.
- ICS: stable UID per occurrence, `SEQUENCE` from the event version.

### Attendance (PR 3)

- Attendance (`present`, `absent`, `excused`) stays separate from the reply.
  A list view per event for the day, with search, one-tap marking and a
  printable page (no contact data beyond name and group).
- Marking is audited. Only project members can mark; there is no public view.
- Export (CSV, admin only) gets an attendance column.

### Order and size

Three pull requests in this order: reminders and deadlines, series,
attendance. Each ships with tests, Gettext strings (English source, German and
French complete), documentation and a changelog entry. Release 0.3.0 after the
third.

## Options not chosen

- **Reminders as separate Oban jobs per participant at creation time:** many
  rows that must all be changed when the date moves. A periodic check against
  rules is simpler and always reads current data.
- **Pre-creating all occurrences of a series:** unbounded for series without end.

## Consequences

- Moving an event moves its reminders without rewriting jobs.
- The cron jobs need Oban's cron plugin to run on exactly one node, as with
  Keila's other periodic jobs.
- Series add the largest amount of logic. Daylight saving time and missing
  dates (fifth Monday) need dedicated tests.
