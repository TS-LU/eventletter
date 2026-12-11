# 0012. REST API for event types and events

- Status: Accepted
- Date: 2026-12-11

## Context

Keila's REST API covers contacts, segments, campaigns, forms, templates and
senders. Since ADR 0010 it can also copy a campaign. Events and event types
exist only in the web interface. Clubs that keep their meeting dates in
another tool (a membership database, a calendar script, a spreadsheet export)
have to type every meeting in by hand.

The roadmap names the next step: list, create and update event types and
events through the project API key, in the style of Keila's campaign API.

Constraints: ADR 0008 (own modules, few and marked changes to Keila files),
ADR 0009 (nothing is sent without the organiser's check), the API key gives
full access to one project.

## Options

1. **Full API at once:** events, participants, replies, sending, cancelling,
   attachments and reminders. Covers every case, but sending through the API
   bypasses the preview and send check of ADR 0009, and the surface is large
   to keep stable before 1.0.
2. **Read only:** list and show. Safe, but does not remove the manual typing.
3. **Read and write the event data, no sending:** list, show, create and
   update for event types and events. Events created through the API are
   drafts; invitations, updates and cancellations stay in the web interface.

## Decision

Option 3.

### Paths

All under `/api/v1`, with the same `Authorization: Bearer <project API key>`
header as the rest of the API.

| Method | Path | Action |
|---|---|---|
| GET | `/event-types` | List the event types of the project, sorted by name |
| GET | `/event-types/:id` | Show one event type |
| POST | `/event-types` | Create an event type |
| PATCH, PUT | `/event-types/:id` | Update an event type |
| GET | `/events` | List events; `period=upcoming` (default), `past` or `all`; `include_archived=true` adds archived events |
| GET | `/events/:id` | Show one event |
| POST | `/events` | Create an event as a draft |
| PATCH, PUT | `/events/:id` | Update an event |

There is no delete. Deleting an event removes replies and history, and the
web interface asks before it; the API leaves that to people.

### Format

Like the campaign API: the request body is `{"data": {...}}`, a response is
`{"data": {...}}`, a list adds `{"meta": {"page", "page_count", "count"}}`
with all items on one page. Ids are the public ids (`nevt_…` for types,
`nev_…` for events). Times are ISO 8601; they are stored and returned in UTC,
together with the event's `time_zone`. Every operation is described in the
OpenAPI document at `/api/v1/openapi`, which also validates the requests.

### Fields

Event types, writable: `name`, `reply_mode`, `allow_maybe`,
`reply_deadline_hours`, `language`, `sender_id`, `template_id`, `signatur`.
Read only: `id`, `inserted_at`, `updated_at`.

Events, writable: `title`, `description`, `location`, `external_url`,
`invitation_text`, `access_code`, `access_code_in_emails`, `signatur`,
`starts_at`, `ends_at`, `time_zone`, `all_day`, `allow_maybe`,
`reply_deadline`, `change_deadline`, `capacity`, `language`, `sender_id`,
`template_id`; on create also `type_id` and `reply_mode`. `reply_mode` can be
changed later only while no invitations have been sent, as in the web
interface. Read only: `id`, `type_id` after creation, `series_id`,
`occurrence_date`, `state`, `version`, `invitations_sent_at`,
`cancelled_at`, `inserted_at`, `updated_at`.

The same rules as in the web interface apply, because the API calls the same
functions: a `type_id` copies the type's defaults unless the request sets the
field, sender, template and type must belong to the project, the end comes after
the start and the deadlines before it.

### Nothing is sent

Creating an event never sends anything. Updating an event that was already
sent raises its `version` like an edit in the web interface; the organiser
then sees the pending update on the event page and sends it after the check
(ADR 0009). Invitations, participants, replies, attachments, reminders and
cancellation are not part of this API.

### Errors

| Status | When |
|---|---|
| 403 | Missing or unknown API key |
| 404 | The id does not exist or belongs to another project |
| 400 | The request does not match the OpenAPI schema, or a field is invalid (changeset errors, same format as the campaign API) |

### Who made the change

Changes through the API appear in the event history as made by the user who
owns the API key. For this the authorization plug also stores the key's user
id in the connection; this one marked line is the only change to a Keila file
and is listed in docs/upstream.md.

### Code

Own controllers, views and OpenAPI schemas next to Keila's
(`KeilaWeb.ApiEventTypeController`, `KeilaWeb.ApiEventController`), routes in
the existing `/api/v1` scope with a marker comment, no new tables and no
migration.

## Options not chosen

- **Sending and cancelling through the API:** would skip the preview and the
  send check. Can be added later with the same check as a separate action
  once there is a real need.
- **Participants and replies:** personal data of members; needs its own
  decision about which fields leave the instance.
- **Calendar feed (iCal):** dropped for now; no external calendar is planned.

## Consequences

- External tools can create and keep meetings up to date without typing
  them twice; organisers still check and send in the web interface.
- Eight new endpoints in the OpenAPI document. Their fields are part of the
  public interface and change only with a changelog entry.
- One marked line in Keila's API authorization plug.
- Ships with tests per endpoint (authorization, other project, invalid
  fields), docs/api.md, a changelog entry and updates to docs/features.md,
  docs/roadmap.md and docs/upgrading.md.
