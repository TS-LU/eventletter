# Configuration

EventLetter is configured with environment variables. With the Compose
example they are set in `.env` next to `compose.yaml`; variables that the
Compose file does not pass yet must also be added to its `environment`
section. EventLetter keeps Keila's variables and adds a few of its own
(marked *EventLetter*). Keila's reference is
https://www.keila.io/docs/configuration.

Values such as `true` are accepted as `true`, `TRUE` or `1`.

## Compose file

These variables are read by `deploy/compose.yaml`, not by EventLetter itself.

| Variable | Description |
|---|---|
| `EVENTLETTER_VERSION` | Image tag to run, for example `0.10.0`. See the [releases](https://github.com/TS-LU/eventletter/releases) |
| `POSTGRES_PASSWORD` | Password of the database user, used for the database and for `DB_URL` |
| `HOST_PORT` | Port on `127.0.0.1` of the host for the reverse proxy, default `4000` |
| `MAILPIT_UI_AUTH` | `user:password` for the Mailpit web interface of a test instance |

## Required

| Variable | Description |
|---|---|
| `URL_HOST` | Public domain of the instance |
| `SECRET_KEY_BASE` | Secret of at least 64 characters; the application does not start with a shorter one |
| `DB_URL` | PostgreSQL connection URL (set by `compose.yaml`) |
| `MAILER_SMTP_HOST` | SMTP server for system emails |
| `MAILER_SMTP_FROM_EMAIL` | Sender address for system emails |
| `MAILER_SMTP_PASSWORD` | SMTP password |

## Administrator

| Variable | Description |
|---|---|
| `KEILA_USER` | Email address of the first administrator (default `root@localhost`) |
| `KEILA_PASSWORD` | Required on first production start only. Use at least 10 characters |

## Instance

| Variable | Default | Description |
|---|---|---|
| `URL_SCHEMA` | `https` on port 443 | `http` or `https` |
| `URL_PORT` | `443` for https | Public port |
| `URL_PATH` | `/` | Path if EventLetter runs in a sub-path |
| `URL_ADDITIONAL_ORIGINS` | empty | *EventLetter.* Further [addresses](#further-addresses) at which the interface may be opened, comma-separated |
| `PORT` | `4000` | Port inside the container |
| `DISABLE_REGISTRATION` | `false` | Set to `true` so that only the administrator can create users |
| `DISABLE_UPDATE_CHECK` | `false` | *EventLetter.* Once a day the server asks `api.github.com` for the releases of EventLetter, so that administrators see when a newer version is out. GitHub sees the IP address of the server with this request; no data of the instance is sent, and browsers of users are not involved. `true` turns the check off |
| `EXPORTS` | `summary` | *EventLetter.* The most a project may export: `off` nothing, `summary` numbers and contents without lists of people, `full` also participant lists, poll results and the project ZIP. A project can be stricter in its settings on the tab "Data" ([ADR 0025](adr/0025-export-levels.md)). The contact export of Keila is not part of this |
| `TRASH_DAYS` | `30` | *EventLetter.* Days a deleted item stays in the trash. A project can set fewer |
| `CRON_OFFSET_MINUTES` | `0` | *EventLetter.* Minutes from 0 to 1439 by which all timed jobs run later, for example the nightly cleanup. Use different values when several instances run on one server, so that their jobs do not start at the same time. Times are UTC. Jobs that run every minute stay as they are. The host's own cron job for `ops/backup.sh` is not affected. Another value stops the start with a message |
| `ADMIN_API_ENABLED` | `false` | *EventLetter.* `true` switches on the interfaces for monitoring and operation below `/api/admin/v1`, which need a [key of the instance](admin-api.md) |
| `ADMIN_API_RATE_LIMIT_PER_MINUTE` | `60` | *EventLetter.* Requests one instance key may make per minute. `0` means no limit |
| `ADMIN_API_LOG_DAYS` | `180` | *EventLetter.* Days the history of instance keys is kept |
| `MCP_ENABLED` | `false` | *EventLetter.* `true` lets [AI assistants](ai-assistants.md) read events, campaigns, groups and polls of a project at `/mcp`, after signing in or with a project API key |
| `MCP_PERSONAL_DATA` | `false` | *EventLetter.* `true` lets a project share the names, replies and poll answers of people with assistants, under [conditions](ai-assistants.md#names-and-answers). Read the [duties of an operator](operator-duties.md#ai-assistants) first |
| `MCP_RATE_LIMIT_PER_MINUTE` | `60` | *EventLetter.* Requests one connection or key may make at `/mcp` per minute. `0` means no limit |
| `MCP_CLIENT_HOSTS` | `claude.ai,chatgpt.com` | *EventLetter.* Hosts whose AI assistants may ask a person to be connected, separated by commas. `*` means any host ([details](ai-assistants.md#which-assistants-may-ask)) |
| `SENDING_START_HELD` | `false` | *EventLetter.* `true`: every start begins with held sending ([admin-api.md](admin-api.md#stop-sending)) |
| `HEALTH_ENDPOINTS` | `all` | *EventLetter.* Which of `/health/live` and `/health/ready` answer without a key: `all`, `live` or `off` ([admin-api.md](admin-api.md#health)) |
| `DISABLE_SENDER_CREATION` | `false` | Set to `true` so that users can only use shared senders |
| `SOURCE_CODE_URL` | Tag of the running version in the EventLetter repository | *EventLetter.* Source code link in the footer and on the public pages. Set it to your own repository if you run a modified version (AGPL-3.0) |
| `MANAGED_SERVICE` | `false` | *EventLetter.* `true` where you run the instance for somebody else, for example as a hosting provider. The notes before the start then address the person who manages the instance and say what the provider takes care of. The texts refer to a data processing agreement, to daily backups and to updates by the provider, so use it only where that is true. Switching it on shows these notes once, also where the other notes were already acknowledged |
| `TERMS_FILE` | not set | *EventLetter.* Path of a Markdown file with your own terms of use. If it exists, the registration of an account shows the text in a scroll area and asks for the acknowledgement; the time and the version are recorded. Without the file there is no such step. See [Operator duties](operator-duties.md) |
| `BACKUP_KEEP_DAYS` | `7` | *EventLetter.* Days your backups are kept. Use the value of your backup script; the privacy notices of the open registration and of open date polls name it as the time after which deleted data are gone from the backups |
| `BACKUP_DOWNLOAD_DIR` | set in the compose file | *EventLetter.* Folder of the encrypted copy of the latest backup, as the application sees it. Administrators can download it when [the backup script makes one](backup.md#download-in-the-browser) |
| `USER_CONTENT_DIR` | `./uploads` | Upload directory, must be on a volume |
| `USER_CONTENT_BASE_URL` | none | Public URL under which another web server serves `USER_CONTENT_DIR`. When set, EventLetter no longer serves the files itself |
| `HASHID_SALT` | a built-in value | Salt for the short ids in links. A new installation can set its own random value before the first start. Never change it, and never add it to an installation that is in use: existing links stop working. `deploy/compose.yaml` and `deploy/compose.nas.yaml` do not pass it on; add it to the `environment` section of your Compose file |
| `LOG_LEVEL` | `info` | `debug`, `info` or `error`. At `error` the log misses the deleted answers of [open date polls](backup.md#open-date-polls-after-a-restore) |
| `DISABLE_TZDATA_UPDATES` | `false` | Set to `true` on servers without internet access; time zone data is then not updated at runtime |

Recommended for clubs and associations: `DISABLE_REGISTRATION=true`.

## Further addresses

The editors, the contact import and adding a sender use a live connection. It is
accepted only if the page was opened at the host name in `URL_HOST`. Opened at
an IP address or a second name, for example in a VPN, these pages do not work
and a message says so.

List such addresses in `URL_ADDITIONAL_ORIGINS`, separated by commas:

```
URL_ADDITIONAL_ORIGINS=http://192.168.1.20:4000,http://box.tailnet-name.ts.net:4000
```

Each entry is scheme, host and, if it is not the standard one, port, exactly as
in the address bar. Paths and wildcards are refused, and an invalid entry stops
the start with a message. Restart EventLetter after a change. List only names
you control.

- With `URL_SCHEMA=https` the further addresses must use `https` too, because
  the sign-in cookie is only sent over encrypted connections.
- Links in emails, public pages and uploaded pictures keep using `URL_HOST`.
- Passkeys are tied to `URL_HOST` and do not work at another address. Sign in
  there with password and, if set up, the code of your authenticator app.

## System email (SMTP)

System emails are sign-in links, password resets and similar.

| Variable | Default | Description |
|---|---|---|
| `MAILER_SMTP_PORT` | `587` | SMTP port |
| `MAILER_SMTP_USER` | from address | SMTP user |
| `MAILER_SMTP_TLS_MODE` | `auto` | `tls`, `starttls`, `none` or `auto` (STARTTLS required except on port 465) |
| `MAILER_SMTP_AUTH_METHOD` | `auto` | `password`, `none` or `auto` |
| `MAILER_SMTP_VERIFY_SSL_HOST` | `true` | Set to `false` only for a server with a self-signed certificate |
| `MAILER_SMTP_CA_CERT` | none | PEM certificate of a private certificate authority for the SMTP server |
| `MAILER_TYPE` | `smtp` | Only `smtp` is supported for system emails |

The older variables `MAILER_ENABLE_SSL` and `MAILER_ENABLE_STARTTLS` still
work when `MAILER_SMTP_TLS_MODE` is empty; prefer `MAILER_SMTP_TLS_MODE`.

Newsletters and invitations are sent through **senders** that you set up in
the web interface per project. A sender can use SMTP, Amazon SES, Sendgrid,
Mailgun or Postmark.

## Sending

| Variable | Default | Description |
|---|---|---|
| `MESSAGE_RETENTION_DAYS` | `30` | Days after which the text of sent and failed messages is deleted. The message rows, counts and statistics stay |
| `SMTP_MAX_CONNECTIONS` | `3` | The most SMTP connections the instance holds open at the same time, from 1 to 5. One connection is kept for system emails (sign-in, notices), the others deliver campaigns, so a value of 1 can briefly use two. Delivery waits for a free connection. Raise it only if your mail server allows more parallel connections |
| `DISABLE_PRECEDENCE_HEADER` | `false` | Set to `true` to leave out the `Precedence: bulk` header |
| `ENABLE_QUOTAS` | `false` | Sending credits per account, from Keila's hosted service. Not needed for self-hosted instances |

## Returned emails

*EventLetter.* A mail server that cannot deliver an email sends a report back to
the sender. EventLetter can read these reports from a mailbox and mark the email
as bounced. Off unless `BOUNCE_IMAP_HOST` is set.

| Variable | Default | Description |
| --- | --- | --- |
| `BOUNCE_IMAP_HOST` | empty | IMAP server of the mailbox. The connection always uses TLS and checks the certificate |
| `BOUNCE_IMAP_PORT` | `993` | Port for IMAP over TLS. STARTTLS on port 143 is not supported |
| `BOUNCE_IMAP_USER` | empty | Required with a host |
| `BOUNCE_IMAP_PASSWORD` | empty | Required with a host. An app password if the provider offers one |
| `BOUNCE_IMAP_FOLDER` | `INBOX` | Folder that receives the reports, in ASCII |

- One mailbox per instance. Use the one that receives the returns of your sender
  address. If several senders return to different addresses, forward the reports
  to this mailbox.
- The mailbox is read every ten minutes, 200 emails at a time. Nothing in it is
  moved, deleted or marked as read. Of emails that are not delivery reports only
  the `Content-Type` header is fetched.
- A report counts if it follows the standard format (RFC 3464), returns the
  header `X-Eventletter-Message` and names the recipient of that email as
  failed. Reports about a delay, out-of-office replies and reports in other
  formats are ignored.
- Emails of Amazon SES senders are not marked from the mailbox; SES reports
  their bounces itself.
- When the mailbox is set up for the first time, it is read from its oldest
  email on, so new reports in a large mailbox take a while to appear. Start with
  an empty folder if you can.
- Reports are not authenticated. Somebody who got an email can send a report
  for that one email; this marks it and changes nothing else.
- The email is marked as bounced. The contact is not changed and nobody is
  unsubscribed. Remove or correct the address yourself.
- Providers that only allow sign-in with OAuth, such as Microsoft 365, do not
  work.
- Errors appear in the log as `Bounce mailbox could not be read`.

## Sender domain

Use a separate subdomain for bulk email, for example `mail.example.org`,
so that problems with bulk email do not affect your normal mailbox.
Set up at your DNS provider, following the instructions of your sending service:

- **SPF**: allow the sending service for the subdomain
- **DKIM**: publish the key of the sending service
- **DMARC**: start with `p=none` and a report address, tighten later

Set a reply-to address in the sender so that replies reach a real mailbox.

## Spam protection for forms

| Variable | Description |
|---|---|
| `CAPTCHA_PROVIDER` | `hcaptcha` (default) or `friendly_captcha` |
| `CAPTCHA_SITE_KEY`, `CAPTCHA_SECRET_KEY` | Keys from the provider. Without both, forms have no captcha |
| `CAPTCHA_VERIFY_URL` | Verification endpoint, only for a self-hosted or EU endpoint of the provider |
| `CAPTCHA_SCRIPT_URL` | Script URL of the provider, same use |

The older names `HCAPTCHA_SITE_KEY`, `HCAPTCHA_SECRET_KEY`, `HCAPTCHA_URL` and
`CAPTCHA_URL` still work.

Without both keys, no page shows a captcha, none is checked and nothing is
loaded from a captcha provider. Public forms keep their hidden trap field, and
repeated password reset requests are still slowed down. If anyone may register
on your instance, configure a captcha.

## Database

| Variable | Default | Description |
|---|---|---|
| `DB_ENABLE_SSL` | `false` | Connect to PostgreSQL over TLS |
| `DB_VERIFY_SSL_HOST` | `true` | Check the certificate of the database server |
| `DB_CA_CERT` | none | PEM certificate of a private certificate authority for the database |
| `DB_SCHEMA` | `public` | PostgreSQL schema for all tables, for a shared database |

## Sign-in and sessions

| Variable | Default | Description |
|---|---|---|
| `TRUSTED_PROXIES` | `127.0.0.1,::1` | *EventLetter.* Comma-separated addresses or ranges (`172.16.0.0/12`) of reverse proxies whose `X-Forwarded-For` header is trusted. Only for requests from these addresses the brake for wrong passwords also counts per IP address (with IPv6 per /64 network); otherwise it counts per email address only. Add the address the proxy has as seen from the app, for example the Docker gateway. Open [date polls](polls.md#open-date-polls) limit the requests per visitor only for requests from these addresses; otherwise only per poll. A visitor can also send 60 public forms per hour, counted only for requests from these addresses. See [two-factor.md](two-factor.md) |
| `SES_SNS_TOPIC_ARNS` | empty | *EventLetter.* Comma-separated ARNs of the Amazon SNS topics that may report bounces and complaints of Amazon SES. Empty accepts every validly signed topic, also one of another AWS account. Set it when you use SES |
| `SESSION_DAYS` | `14` | *EventLetter.* Days a session lasts with the box "Stay signed in on this device" (checked by default). Without the box a session lasts one day. A session is extended when less than half of its time is left, so it ends only after this time without use. From 1 to 30 |
| `SESSION_MAX_DAYS` | `30` | *EventLetter.* Days after sign-in when every session ends, used or not. From 1 to 30, the lifetime of the session cookie |
| `TWO_FACTOR` | `optional` | *EventLetter.* `optional`: every user can turn on a code from an authenticator app. `required`: users without a second factor have to set it up at their next sign-in before they get in. `off`: no code step and no setup; stored second factors are kept and work again with `optional` or `required`. Any other value stops the start with an error. See [two-factor.md](two-factor.md) |

### Demo instance

These settings are only for an instance that is a public demo
([ADR 0021](adr/0021-demo-instance.md)). Do not set them on a real instance.

| Variable | Default | Description |
|---|---|---|
| `DEMO_MODE` | off | *EventLetter.* `true` or `1`: no email leaves the instance (every delivery is dropped, whatever the sender says), pages that change accounts, senders, API keys or the project are locked ("Locked in the demo."), the buttons that send (invitations, updates, reminders, test emails, sending and scheduling a campaign) are locked with "No emails are sent in the demo.", exports of lists of people, the CSV import and uploads of files are locked, and a banner shows the time of the next reset |
| `DEMO_RESET_HOURS` | `3` | *EventLetter.* From 1 to 24. Only changes the time that the banner shows; the reset itself is made by the operator |
| `DEMO_LOGIN_EMAIL`, `DEMO_LOGIN_PASSWORD` | empty | *EventLetter.* A public demo login. When both are set, the banner on the sign-in page shows them |

Before you set `required`, tell your users and make sure system email works,
because users get notices by email. Keep `SECRET_KEY_BASE` unchanged; the
secrets are encrypted with a key derived from it.

## Theme

*EventLetter.* Optional defaults for logo, colours, fonts and name of all projects. Projects
can override them under **Theme**, see [Theming](theming.md). Empty or invalid
values are ignored.

| Variable | Default | Description |
|---|---|---|
| `THEME_NAME` | `EventLetter` | Name in the menu, footer and page titles |
| `THEME_ACCENT_COLOR` | `#10b981` | Accent colour as `#rrggbb` |
| `THEME_ACCENT_DARK_COLOR` | derived | Accent for text on white |
| `THEME_ACCENT_TEXT_COLOR` | `#ffffff` | Text on accent surfaces |
| `THEME_HEADING_FONT` | `inter` | `inter`, `system-sans`, `humanist`, `serif` or `custom-heading` |
| `THEME_BODY_FONT` | `inter` | `inter`, `system-sans`, `humanist`, `serif` or `custom-body` |
| `THEME_LOGO_FILE` | none | Path inside the container to a PNG or SVG logo |
| `THEME_LOGO_DARK_FILE` | none | Path to a second PNG or SVG logo that is shown in dark mode in place of `THEME_LOGO_FILE`; only used together with it |
| `THEME_HEADING_FONT_FILE` | none | Path inside the container to a WOFF2 font, used with `custom-heading` |
| `THEME_BODY_FONT_FILE` | none | Path inside the container to a WOFF2 font, used with `custom-body` |

The Compose example passes the colour, font and name variables. For the file
variables, mount the files read-only into the container and add the variables
to the `environment` section.

## Events and polls

Events need no extra variables. Reminders and recurring dates run as
background jobs inside the container, also the invitations and reminders of
date polls. Settings per event and event type are described in
[Events](events.md), polls in [Date polls](polls.md).

| Variable | Default | Description |
|---|---|---|
| `POLLS_CALENDAR_CHECK` | off | *EventLetter.* `true` or `1`: invited people of a date poll can [compare the dates with their own calendar](polls.md#comparing-with-ones-own-calendar). The server then fetches addresses that people type in. It stays off after an update; read [what you have to do first](operator-duties.md#comparing-with-a-calendar) |

For the comparison the server has to reach other servers on port 443. Behind a
reverse proxy set `TRUSTED_PROXIES` (see [Sign-in and
sessions](#sign-in-and-sessions)): only then does the limit of one comparison at
a time also apply per network.
