# Instance keys

Keys for monitoring and operating a whole instance. They are for scripts and
monitoring tools of the person who runs the server, and give no access to
contacts, emails, senders or accounts. The keys of a project are something else
and are described in [api.md](api.md).

This part is **off** until you set `ADMIN_API_ENABLED=true`
([configuration.md](configuration.md)). Without it every path below
`/api/admin/v1` answers 404.

## Create a key

In the browser, as an administrator of the instance: **Account and info**,
**Instance keys**. The key is shown once.

On the command line, for automation. The key is the only thing printed:

```sh
docker compose exec app bin/keila eval \
  'Keila.ReleaseTasks.create_instance_key("monitoring", ["status"], 90)'
```

A key starts with `eli_`. Only its hash is stored. A key created in the browser
belongs to the person who created it and stops working when that person is no
longer an administrator. A key created on the command line belongs to nobody;
it is listed as "Command line" and every administrator can revoke it.

## Rights

| Right | Allows |
|---|---|
| `status` | Read the state of the instance |
| `metrics` | Read numbers, without personal data |
| `sending` | Stop and resume sending |
| `maintenance` | Switch the maintenance mode |

A new key has only the rights you choose; `status` is preselected. Give a
monitoring tool `status` and `metrics` only. No key can create or change keys.

## Lifetime

A key is valid for 30, 90 (default) or 365 days. There is no key without an end.
Create the next key before the old one expires, change your script and revoke
the old one. You can also limit a key to address ranges, for example
`192.0.2.0/24`.

## Requests

```
Authorization: Bearer eli_…
```

- The key goes into the header only, never into the address.
- HTTPS is required. Plain HTTP is accepted only from the same machine. Behind a
  reverse proxy, set `TRUSTED_PROXIES` to the address of the proxy and let it
  send `X-Forwarded-Proto` and `X-Forwarded-For`.
- There is no access from web pages of other origins (no CORS).
- A request body may have 4 KB at most.

| Answer | Meaning |
|---|---|
| 400 | Not HTTPS |
| 401 | No key, or a wrong, expired or revoked one, or from an address it does not allow |
| 403 | The key lacks the right that is named in the answer |
| 404 | The part is switched off |
| 413 | Body too large |
| 429 | Too many requests; `Retry-After` says how long to wait |

A key may make 60 requests a minute (`ADMIN_API_RATE_LIMIT_PER_MINUTE`). After
20 refused keys from one address within ten minutes, that address waits.

## Health

No key needed, and nothing but yes or no in the answer. They work whether or
not `ADMIN_API_ENABLED` is set.

| Path | Answer |
|---|---|
| `GET /health/live` | 200 `{"status":"ok"}` while the application answers |
| `GET /health/ready` | 200 `{"status":"ready"}`, or 503 `{"status":"not_ready"}` when the database does not answer, a migration is open or the job queue is down |

The answer of `ready` is kept for two seconds. `HEALTH_ENDPOINTS` is `all`
(default), `live` or `off`. The compose file of the release uses `live` as the
health check of the container.

## State

`GET /api/admin/v1/status` (right `status`):

```json
{"data": {
  "version": "0.10.0", "revision": "…", "started_at": "…", "uptime_seconds": 12345,
  "database": {"ok": true, "migrations": {"applied": 100, "expected": 100, "pending": 0}},
  "queues": {"mailer": {"available": 0, "executing": 0, "scheduled": 0, "retryable": 0, "oldest_age_seconds": null}},
  "sending": {"state": "open", "reason": null, "since": null, "set_by": null, "start_held": false},
  "maintenance": {"enabled": false, "message": null, "retry_after_seconds": 600, "since": null, "set_by": null},
  "activity": {"sending_now": false, "running_campaigns": 0, "executing_jobs": 0},
  "backup": {"state": "ok", "last_success_at": "…", "age_hours": 6, "stale": false},
  "polls": {"deletion_overdue": 0},
  "open_polls": {"deletion_overdue": 0},
  "update": {"check_enabled": true, "newer_version": null}
}}
```

Look at `activity` before an update or a backup. `revision` is the state of the
sources the image was built from, or `null`. `backup` needs
`BACKUP_STATUS_FILE` ([backup.md](backup.md)). `open_polls.deletion_overdue` is
the number of open date polls whose answers, or email addresses of people who
answered, should have been deleted more than 24 hours ago; anything but 0 means that the hourly job does not run or fails.
`polls.deletion_overdue` is the same for the other polls: the number of those
whose answers should have been deleted more than two days ago by the daily job.
The answer is up to ten seconds old.

## Stop sending

`PUT /api/admin/v1/sending` (right `sending`):

```json
{"state": "held", "reason": "Restoring a backup"}
```

The answer is the new state, as in `sending` of the state above. The same state
twice changes nothing. `reason` has 200 characters at most. Do not write
personal data into it: everyone who is signed in can read it.

While sending is held:

- No newsletters, invitations, reminders or single emails leave the instance.
  They stay in the queue. A delivery that is running stops within seconds.
- Requests of the project API that would send (send or schedule a campaign,
  `POST /api/v1/messages`) answer 503 with `sending_held`.
- System emails are still sent: sign-in, second factor, password, invitations of
  team members and notices to administrators.
- Every signed-in person sees a band with the reason and the time. The
  administrators of the instance also see which key held it, and get an email
  when sending is held and when it is released.

Release it with the same path, or in the browser with the button in the band:

```json
{"state": "open", "on_resume": "keep_paused"}
```

`on_resume` says what happens to scheduled newsletters whose time passed during
the hold. Single emails, invitations and reminders that wait in the queue are
sent after the release in every case.

| `on_resume` | Newsletters that were due |
|---|---|
| `keep_paused` (default) | They wait. Someone sends each one, gives it a new time or removes the time |
| `send_missed` | They are sent now |
| `skip_missed` | Their time is removed, they are drafts again |

The state is stored in the database and stays after a restart. With
`SENDING_START_HELD=true` **every** start of the instance holds sending, whatever
was stored. Set it before you restore a backup or start a copy, so that the copy
sends nothing by itself. Remove it afterwards, or the next restart holds sending
again.

## Maintenance mode

`PUT /api/admin/v1/maintenance` (right `maintenance`):

```json
{"enabled": true, "message": "Back at 10 pm", "retry_after_seconds": 600}
```

`message` (200 characters at most, shown to visitors) and `retry_after_seconds`
(1 to 86400, default 600) are optional. `{"enabled": false}` ends it, as does the
button in the band that administrators of the instance see. The same state twice
changes nothing.

While it is on:

- The interface, the public pages (forms, polls, events) and the project API
  answer 503 with `Retry-After`.
- Unsubscribing keeps working and is stored, also in one click from the mail
  program. Links in emails lead on, without being counted. The sign-in and the
  reset of a password stay open.
- Health checks, `/api/admin/v1` and static files answer as usual.
  Administrators of the instance can sign in and use the interface.
- Nothing is sent, and the job queues rest except the one of the system emails.
  Sign-in codes and notices still go out.
- When it ends, the queues go on. Scheduled newsletters that became due wait for
  a person, as after [held sending](#stop-sending) with `keep_paused`.

For a consistent backup or copy, switch it on and wait until
`activity.executing_jobs` of the state is 0. The application keeps running with
an open database: for a copy of the database files, stopping the container
remains the safe way. Administrators who keep working in the interface change
the database too.

## Numbers

`GET /api/admin/v1/metrics` (right `metrics`): projects, user accounts, groups,
contacts by status, campaigns by state, emails sent and failed in the last hour,
24 hours and 30 days, jobs by queue, and the size of the database and of the
stored files. With `?by=project` also per project, with the name of the project.
No names of people, no addresses, no texts.

With `?format=prometheus` or `Accept: text/plain` the answer is in the
Prometheus text format:

```yaml
scrape_configs:
  - job_name: eventletter
    scheme: https
    metrics_path: /api/admin/v1/metrics
    params: {format: [prometheus]}
    authorization: {credentials_file: /etc/prometheus/eventletter.key}
    scrape_interval: 1m
    static_configs: [{targets: ["newsletter.example.org"]}]
```

The numbers of sent and failed emails come from the stored emails. Deleting a
campaign for good removes its emails, and the numbers become smaller. The answer
is up to thirty seconds old. If it cannot be computed in time, the answer is 503
with `Retry-After`.

The interface is described at `/api/admin/v1/openapi`.

## History

The page "Instance keys" shows the last 100 entries: keys created and revoked,
expired keys that were used, and the number of refused requests per hour. No
addresses are stored. Entries are removed after `ADMIN_API_LOG_DAYS` (180).
