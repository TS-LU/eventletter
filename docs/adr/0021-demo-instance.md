# 0021. Demo instance

- Status: Accepted
- Date: 2026-12-12

## Context

People who look at EventLetter want to click through it before they install it.
A public demo has to be safe to leave open: nobody may use it to send email,
change the account of the demo login, add a mail server, take data out or put
files in. It should repair itself, so that nobody has to clean up after
visitors.

Constraints: ADR 0008 and ADR 0018 (own modules, few marked changes to Keila
files); sending, auth and runtime configuration are the zone where changes need
the most care.

## Options

1. **A fork or a branch for the demo.** Drifts from the product.
2. **A mode of the same code (`DEMO_MODE`)** with a plug that locks pages and
   one switch in the send path.
3. **Only network rules** (no outgoing connections, a reverse proxy that blocks
   paths). Does not stop a message from being marked as sent, and the product
   would not tell the visitor why something does not work.

## Decision

Option 2.

- `DEMO_MODE=true` is read when it is needed (`Keila.Demo.enabled?/0`), not at
  build time. There is no change in `config/runtime.exs`. The image is the same
  as for every instance.
- **No email at all.** `Keila.Mailer.deliver/2` is the one place where all email
  leaves the application: campaigns, events, polls, test emails, system emails.
  In the demo it drops the email and returns a made-up id. This is the
  safety net below the locked buttons. Only a log line without content is
  written. The operator also runs the demo container without a route to the
  Internet, as a second barrier.
- **Locked pages.** `KeilaWeb.DemoPlug` runs after the session plug. A locked
  request goes back to the project list with the message "Locked in the demo."
  Locked for every method: the administration, new and deleting projects,
  forms of senders, API keys, CSV import and exports of lists of people.
  Everything that sends is locked as well (invitations, updates, reminders,
  messages, test emails, resending, and in the campaign editor sending,
  scheduling and the test email), with the message "No emails are sent in the
  demo."; previews, the send check and statistics stay open. The mailer drop
  below is the second barrier for anything that was missed.
  Locked for changes only: the account (password, email, second factor), the
  project name, theme and senders, uploads of files.
- **The demo login is a normal user**, not an administrator, in an own project
  with invented data.
- **A banner** says that the data is invented, when it is reset next
  (`DEMO_RESET_HOURS`) and, on the sign-in page, the login the operator chose
  to show (`DEMO_LOGIN_EMAIL`, `DEMO_LOGIN_PASSWORD`).
- The reset (a copy of a prepared database) and the seed data are made by the
  operator's scripts, not by the application.

## Consequences

- One marked function in `lib/keila/mailer.ex`, one line in the router, one
  component call in the layout; each is listed in `docs/upstream.md`.
- A test for every rule in `Keila.Demo.locked?/2` keeps the list honest. A new
  page that hands out or takes in files or lists of people must be added to it.
- Pages inside a LiveView that save over the socket are covered by locking the
  page that mounts them. The plug cannot see uploads that go over the socket
  of a page that stays open (images in the editor, attachments of an email or
  a template). For these three `allow_upload` calls the largest size is one
  byte in the demo (`Keila.Demo.max_upload_size/1`), so every real file is
  refused. The reset empties the uploads folder as well.
- The paths are compared in their decoded form, as the router matches them.
