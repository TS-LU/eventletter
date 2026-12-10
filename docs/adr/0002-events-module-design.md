# 0002. Design of the events module

- Status: Accepted
- Date: 2026-12-10

## Context

ADR 0001 decided to build events as an in-tree module of the Keila fork.
This record fixes the data model, the reply logic, the security of personal
reply links and how messages are sent, before any code is written.

Relevant upstream facts (Keila 0.40.2):

- Every record belongs to a project (`project_id`); `Keila.Schema` offers
  `validate_assoc_project/3` to keep associations inside one project.
- Contacts have a status `active | unsubscribed | unreachable`. Segments select
  contacts with a filter.
- Public links (unsubscribe, double opt-in) are HMAC-signed URLs, checked with
  constant-time comparison (`Keila.Mailings.valid_unsubscribe_hmac?/3`).
- `Keila.Mailings.TransactionalMessage.deliver/2` renders a message and stores
  it in `messages`; Oban workers deliver it through the project's sender with
  rate limits. Message bodies are pruned after `MESSAGE_RETENTION_DAYS`.
- Oban cron runs periodic jobs; `tz` provides the time zone database.

## Decision

### Modules

- Context `Keila.Events` in `lib/keila/events/` with schemas under
  `lib/keila/events/schemas/`.
- LiveViews and controllers `KeilaWeb.Event*`, public reply pages in
  `KeilaWeb.PublicEventController`.
- Routes under `/projects/:project_id/events` (authenticated) and `/e/...`
  (public). One menu entry "Events".
- Migrations only add tables. Existing Keila tables are not changed.

### Data model

| Table | Purpose and key fields |
|---|---|
| `event_types` | Reusable defaults per project: name, reply mode, visibility, deadline offset, reminder rules, guest options. Copied into an event when it is created; later changes to the type do not affect existing events |
| `event_series` | Recurrence: rule, local start time, time zone, end date or count, exceptions, horizon |
| `events` | One occurrence: project, optional series and `occurrence_date` (unique per series), title, description, location, external URL, `starts_at`/`ends_at` (UTC) plus time zone, all-day flag, reply mode, visibility, reply deadline, change deadline, capacity, guests allowed, language, sender, lifecycle state, `version` |
| `event_participants` | One row per invited contact or registered guest: event, optional contact, guest name and email (open events only), reply state, guest count, `replied_at`, `replied_by` (self, organiser, system), attendance (separate field), `link_version` |
| `event_notifications` | Outbox: event, participant, kind (invitation, update, cancellation, reminder, confirmation), event version, dedupe key (unique), state, attempts, message id |
| `event_audit_entries` | Who changed what: actor type and id, action, old and new state, time. No message content |

Unique constraints: `(event_id, contact_id)` where contact is set;
`(series_id, occurrence_date)`; notification dedupe key.
Foreign keys use `ON DELETE` rules so that deleting a contact removes its
participant rows on future events and anonymises them on past events.

### Reply modes and states

Reply mode and visibility are separate fields.

| Mode | Initial state | Allowed replies | Counted as expected |
|---|---|---|---|
| `opt_in` | `pending` | accept, decline | `accepted` |
| `opt_out` | `planned` | decline, accept, accept again after decline | `planned` + `accepted` |
| `explicit` | `pending` | accept, decline, optional `maybe` | `accepted` |
| `open` | no row until registration | register, cancel after email check | `accepted` |
| `info` | no reply | none | not applicable |

Further states: `waitlisted` (not counted), `cancelled_by_organiser`.
`planned` is never shown or exported as "accepted". `declined` does not change
the contact's newsletter status. Delivery state and attendance are stored
separately from the reply state.

State changes go through one function, `Keila.Events.reply/3`, which checks
mode, deadline and capacity in one transaction and locks the event row
(`SELECT ... FOR UPDATE`) when capacity is set. Opt-out together with a
capacity is rejected unless the number of invitations fits the capacity.
After invitations are sent, the reply mode cannot be changed.

### Who is invited

Organisers choose segments or single contacts. Before sending, the list is
shown and then stored as participant rows (snapshot). Later segment changes do
not invite anyone automatically. Contacts with status `unsubscribed` or
`unreachable` are excluded by default.

### Personal reply links

- Link format: `/e/:participant_id/:link_version/:hmac`, where the HMAC is
  computed over participant id and link version with a key derived from
  `SECRET_KEY_BASE`, like Keila's unsubscribe links. Compared in constant time.
- Nothing secret is stored in the database. Revoking a link increments
  `link_version`; old links stop working.
- `GET` on the link is read-only: it checks the HMAC, puts the participant id
  into a short-lived, event-scoped session and redirects to `/e/r/:event_id`
  without the HMAC in the URL. Replies are `POST` with CSRF protection and rate
  limits. Mail scanners that open links cannot change a reply.
- Reply pages send `Cache-Control: no-store` and `Referrer-Policy: no-referrer`,
  load no third-party resources and show only the event and the participant's
  own reply, never other participants.
- Forwarded links work for whoever holds them; the reply page says so and
  organisers can reissue a link.

### Sending

- All event emails are created through `TransactionalMessage` and delivered by
  Keila's existing workers and senders. There is no second mailer.
- A notification row is written first (outbox). An Oban job checks just before
  sending that the event is not cancelled, the version is current and the
  participant still qualifies, then hands the message to Keila.
  The dedupe key prevents duplicates on retries. SMTP can still deliver twice
  after an ambiguous failure; this is accepted and documented.
- Reminders are scheduled from rules (for example 3 days before) and are
  cancelled with the event.
- Calendar data (ICS) uses a stable UID per occurrence and an increasing
  `SEQUENCE`; attendee lists are never included. Keila's messages have no
  attachments today (no `attachment` handling in `lib/keila/mailings`), so the
  first version offers the ICS file as a download on the reply page. Attaching it
  to emails needs a change to Keila's mail building and gets its own ADR.

### Recurring events

- Rules supported at first: weekly, monthly by day of month, monthly by n-th
  weekday (including "last"), yearly. A missing date (for example a 5th Monday)
  skips that month.
- A daily Oban cron job creates occurrences up to the horizon (default 90 days).
  `(series_id, occurrence_date)` makes this safe to repeat.
- Local time plus time zone are stored; UTC is computed per occurrence, so
  daylight saving time is handled correctly.
- Each occurrence has its own participants, replies, deadline and links.
  Editing a series affects only future occurrences without sent invitations,
  unless the organiser chooses otherwise.
- Invitations for new occurrences are created as drafts by default and need a
  click to send.

### Permissions

Keila's project membership decides who can manage events. Exporting
participant lists needs the project admin role. No public list of participants.

### Languages

All new strings go through Gettext. English is the source; German and French
are kept complete. Event content is entered by organisers in the language they
choose per event.

## Options not chosen

- **Random tokens stored as hashes** instead of HMAC links: equally safe, but the
  raw token would have to be stored in the rendered message body until it is
  pruned, and it adds a table. HMAC with a version counter gives revocation
  without storing any secret.
- **Separate mail queue for events**: duplicates Keila's rate limits and sender
  logic.

## Consequences

- Rotating `SECRET_KEY_BASE` invalidates all reply links, as it already does
  for unsubscribe links. This is documented.
- The outbox and audit tables grow; a pruner removes entries of archived events
  after a configurable period.
- Each milestone in [docs/roadmap.md](../roadmap.md) maps to parts of this record:
  0.2.0 covers types, events, participants, modes, links, sending, overview and
  export; 0.3.0 covers series, reminders, ICS and attendance.
