# REST API

EventLetter keeps Keila's REST API for contacts, segments, campaigns, forms,
layouts (called templates in the API) and senders, and adds:

- copying a campaign with its files (`POST /api/v1/campaigns/:id/actions/clone`,
  see [campaign-attachments.md](campaign-attachments.md)),
- event types and events (this page, [ADR 0012](adr/0012-events-api.md)).

The full description of every endpoint is the OpenAPI document of your
instance at `/api/v1/openapi`. The page `/api` shows it in a browser.

## API key

Create a key under **API Keys** in the project menu. A key belongs to one
project and has these rights:

| Right | Allows |
| --- | --- |
| Read | `GET` requests and rendering a message without sending it. Every key has it |
| Create, change and delete | All other requests, except the ones that send |
| Send emails | Sending and scheduling campaigns, `POST /messages`, submitting a form, changing a campaign that is scheduled or being sent, or the segment or layout it uses, and changing a published event while people are on its waiting list |

A new key only reads unless you choose more, and expires after 90 days. Keys
created with an earlier version have all rights and do not expire. A request
that needs a right the key does not have gets `403` with the name of the right.

Send the key with every request:

```sh
curl https://news.example.org/api/v1/events \
  -H "Authorization: Bearer <project API key>"
```

A request without a valid key gets `403`. Ids of another project answer
`404`, as if they did not exist.

A key can also connect an [AI assistant](ai-assistants.md).

Creating a key asks for your password again, with two-factor sign-in also for a
code. A key keeps working after a password change; delete keys that you no longer
trust.

## Format

Requests and responses are JSON. The fields of a request go into `data`:

```json
{"data": {"title": "Monthly meeting", "starts_at": "2027-01-14T18:30:00Z"}}
```

A list returns all items at once, with `meta.count`. Times are ISO 8601.
They are returned in UTC; the `time_zone` of the event says how they are shown
in emails and on reply pages. Errors come as `{"errors": [...]}` with status
`400` when a field is invalid.

## Event types

| Method | Path | |
|---|---|---|
| GET | `/api/v1/event-types` | All event types, sorted by name |
| GET | `/api/v1/event-types/:id` | One event type |
| POST | `/api/v1/event-types` | Create; `name` is required |
| PATCH | `/api/v1/event-types/:id` | Update |

Fields: `name`, `reply_mode` (`opt_in`, `opt_out`, `explicit`, `info`),
`allow_maybe`, `reply_deadline_hours`, `language`, `sender_id`,
`template_id`, `signatur`. Changes to a type apply to events created later.

```sh
curl -X POST https://news.example.org/api/v1/event-types \
  -H "Authorization: Bearer <project API key>" \
  -H "Content-Type: application/json" \
  -d '{"data": {"name": "Monthly meeting", "reply_mode": "explicit", "reply_deadline_hours": 48}}'
```

## Events

| Method | Path | |
|---|---|---|
| GET | `/api/v1/events` | Upcoming events, soonest first. `?period=past` or `?period=all` for the others, `&include_archived=true` adds archived events |
| GET | `/api/v1/events/:id` | One event |
| POST | `/api/v1/events` | Create a draft; `title` and `starts_at` are required |
| PATCH | `/api/v1/events/:id` | Update |

Fields you can set: `title`, `description`, `location`, `external_url`,
`online_meeting_url` (only `https://`),
`invitation_text`, `access_code`, `access_code_in_emails`, `signatur`,
`starts_at`, `ends_at`, `time_zone`, `all_day`, `reply_mode`, `allow_maybe`,
`reply_deadline`, `change_deadline`, `capacity`, `language`, `sender_id`,
`template_id`, and on create `type_id`. With `type_id`, the type's settings
fill the fields you leave out.

Read only: `id`, `series_id`, `occurrence_date`, `state`, `version`,
`invitations_sent_at`, `cancelled_at`, `inserted_at`, `updated_at`.

```sh
curl -X POST https://news.example.org/api/v1/events \
  -H "Authorization: Bearer <project API key>" \
  -H "Content-Type: application/json" \
  -d '{"data": {"type_id": "<event type>", "title": "January meeting",
       "starts_at": "2027-01-14T18:30:00Z", "ends_at": "2027-01-14T20:30:00Z",
       "time_zone": "Europe/Luxembourg", "location": "Club house"}}'
```

### What the API does not do

- **Nothing is sent.** A new event is a draft. Invite people and send the
  invitation from the event page, after the preview and the check.
- An update of an event that was already sent raises its `version`. The
  event page then offers to tell the invited people; the API does not send
  this update.
- `reply_mode` changes only while no invitation has been sent. Afterwards a
  different value is refused with a validation error (`400`); the current
  value can still be sent.
- Cancelled and archived events cannot be changed (`400`).
- Events cannot be deleted through the API, and participants, replies,
  attachments and reminders are not part of it.

Changes through the API appear in the event's history under the user who
owns the API key.

## Copying a campaign and dossiers

`POST /api/v1/campaigns/:id/actions/clone` does not copy the dossiers of a
campaign ([dossiers.md](dossiers.md)). There is no API for dossiers yet.

## Deleting contacts and campaigns

`DELETE /api/v1/contacts/:id` and `DELETE /api/v1/campaigns/:id` work as in
Keila, but the deleted item goes to the trash of the project for 30 days
([trash.md](trash.md)). The API cannot restore it or empty the trash; use
the **Trash** page of the project.
