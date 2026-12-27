# Upgrading

1. Read the release notes in [CHANGELOG.md](../CHANGELOG.md), especially
   *Breaking Changes*.
2. Make a backup (see [backup.md](backup.md)) and check that it is complete.
3. Set the new version in `.env`: `EVENTLETTER_VERSION=x.y.z`
4. Pull and restart:

   ```sh
   docker compose pull
   docker compose up -d
   docker compose logs -f eventletter
   ```

Database migrations run automatically on start.

## Notes per version

Each release lists what an operator has to do. Migrations run on start and
only add tables, columns and indexes, so they do not change existing data,
unless the notes of a version say otherwise.

### 0.11.0

The update adds columns for the questions of events and their answers and a
database trigger. No setting has to be changed, and going back to 0.10.0 needs
no database rollback; 0.10.0 does
not erase answers or guest names, neither on a decline nor after the retention
period, so delete them first or go forward again soon. Questions appear only in projects with complete privacy
details. Before you collect health information, add it to your record of
processing activities ([your duties](operator-duties.md#questions-of-an-event)).

### 0.10.0

The update adds two tables and two columns. No setting has to be changed, and
going back to 0.9.0 needs no database rollback. To let AI assistants read a
project, copy the lines `MCP_…` from `deploy/compose.yaml` into your own Compose
file and set `MCP_ENABLED=true` in `.env` ([AI assistants](ai-assistants.md)).
Read [what you have to do first](ai-assistants.md#names-and-answers) before you
also allow names with `MCP_PERSONAL_DATA=true`.

### 0.9.0

The update adds one table. No setting has to be changed, and going back to
0.8.0 needs no database rollback. To have returned emails read, copy the lines
`BOUNCE_IMAP_…` from `deploy/compose.yaml` into your own Compose file and set
them in `.env` ([returned emails](configuration.md#returned-emails)).

### 0.8.0

The update adds two columns to forms, emails and events. Forms, emails and
events that already exist keep their public address; new ones get an address
with a random key ([public addresses](public-addresses.md)). If a program of
yours builds form addresses from the ID, use `public_url` of the API for new
forms; the addresses of new emails and events are copied from the interface.
After going back to 0.7.0, the database needs no rollback, but new addresses
with a random key do not open, and old addresses that were switched off open
again. Forms, emails and events created while on 0.7.0 are not marked as
earlier ones: after updating again, the address with their ID does not open, so
share their new address.

No setting has to be changed. To allow further
[addresses](configuration.md#further-addresses), copy the new line
`URL_ADDITIONAL_ORIGINS` from `deploy/compose.yaml` into your own Compose file
and set the variable in `.env`.

If you run instances for somebody else, `MANAGED_SERVICE=true` is new
([configuration](configuration.md)); with your own Compose file, copy the line
from `deploy/compose.yaml` as well. Without it nothing changes.

Visitors and users without a language in their account whose browser asks for
Luxembourgish first now see Luxembourgish instead of German or French.

- **Databases taken over from Keila older than 0.11.1:** links with the short
  ids of that time, which have no `n` at the start, are no longer accepted.
  That includes form addresses, archive pages and unsubscribe links in emails
  sent back then. All other installations are not affected.
- Keep `HASHID_SALT` as it is. If you never set it, do not add it now, or
  existing links stop working ([configuration](configuration.md)).
- Behind a reverse proxy with `TRUSTED_PROXIES` set, a visitor can send 60
  public forms per hour. A server of yours that posts to `/forms/…` for many
  people should use the API instead.

### 0.7.0

No setting has to be changed. The update adds tables, columns and indexes and
changes no existing data. The paragraphs below say what is new, what stays off or
unchanged until you act, and what to copy to your server.

The update adds the tables `poll_open_settings`, `poll_open_responses` and
`poll_open_votes` for open date polls. Existing polls do not change. Rolling the
migration back deletes these tables with all answers to open polls.

It also adds `poll_open_notifications` and `poll_open_sends` for the emails to
people who answered an open poll. The second one counts emails for less than a
day and holds no addresses. Rolling this migration back deletes both tables.
Before going back to an earlier version, make sure that no email of an open poll
is waiting: its link is only put in when it is sent, which an earlier version
does not do.

A new job deletes the answers of open polls after their time, every hour at
minute 37. It also deletes the email addresses that people left, 14 days after
the end at the latest, and the emails that were sent to them, also from the send
log. The state of the instance ([admin-api.md](admin-api.md#state)) names
polls whose answers are overdue.

Open date polls are available from this version on; no variable switches them.
Before the first one:

- Each project needs its privacy settings, with a link to the privacy policy.
- Set `BACKUP_KEEP_DAYS` to the days your backups are kept; the notice of the
  polls names it.
- Behind a reverse proxy, set `TRUSTED_PROXIES`, so that requests are limited
  per visitor, and stop it from logging paths that start with `/o/`.
- Read [the duties of the operator](operator-duties.md#open-date-polls) and,
  for restores, [backup.md](backup.md#open-date-polls-after-a-restore).

Invited people can compare a date poll with their own calendar. The comparison
is off after the update and has not yet been tried with real calendar services.
Before you switch it on with `POLLS_CALENDAR_CHECK=true`, read
[Comparing with a calendar](operator-duties.md#comparing-with-a-calendar), add it
to your privacy policy and, if you have to keep one, to your record of
processing activities. With Docker Compose, also copy the line about
`POLLS_CALENDAR_CHECK` from `deploy/compose.yaml`. This needs no migration.

`20270101005600_polls_add_retention` adds columns to `project_settings` and
`polls` and changes no data. Existing projects keep the answers of their polls
until somebody enters a period under **Project settings → Data**; the first night
after that deletes the names and answers of all polls whose period is over. New
projects start with 12 months (see
[polls.md](polls.md#how-long-answers-are-kept)).

Campaigns replace the words `%First name%`, `%Name%`, `%Email%` and their
German, French and Luxembourgish spellings with the data of the contact (see
[content-templates.md](content-templates.md#placeholders-for-the-contact)).
A campaign that shows one of these words on purpose now shows the data
instead; write it differently, for example with spaces after the first percent
sign. Everything else in existing campaigns stays as it is.

Emails about events that are created after the update carry a calendar file.
This needs no setting.

`20270101004400_campaign_event_blocks_create` adds the table
`campaign_event_blocks` and changes no data. It remembers which events were
inserted into a campaign, so that the campaign can point out later changes.

`20270101005000_campaign_poll_blocks_create` adds the table
`campaign_poll_blocks` for inserted polls, in the same way.

The update adds the table `poll_history_entries` for the change history of
polls. It records changes from the update on; polls that exist already say
since when. Entries are deleted after 12 months.

The update adds the column `user_passkeys.sign_in_alone`. Passkeys that exist
stay a second step only. People who want to sign in with a passkey alone
remove it and add it again (see [two-factor.md](two-factor.md)).

The update adds the table `backup_download_log`. Copy the new `ops/backup.sh` to
your server; it also deletes old backups when the backup folder is a symbolic
link. To offer the encrypted backup for download,
also copy the two lines about `backup-download` from `deploy/compose.yaml`
(`BACKUP_DOWNLOAD_DIR` and the volume), then follow
[Download in the browser](backup.md#download-in-the-browser).

### 0.6.0

There is no new setting, and no manual step unless you use a shared Amazon SES
sender (see below). Three migrations run on start; they
only add columns, an index and a table, and change no existing data.

The update adds the column `online_meeting_url` to events and polls.

It also adds the columns `polls.notify_organizers`,
`polls.organizers_notified_at` and `poll_participants.notice_pending` with a
small index, and the table `poll_notice_marks`. No poll is switched on by the
update. The email about new answers is sent by the system mailer
(`MAILER_SMTP_*`), like the password emails.

It also adds the column `polls.allow_maybe`. Existing polls keep the answer
"if need be".

If you use or have used a shared Amazon SES sender: earlier versions could write
its access key and secret to the application log. After the update, create a new
access key in AWS, enter it in the shared sender and delete the old key in AWS.
Then check the old logs, including copies in backups or a log service, and
delete those that contain the key.

EventLetter now confirms sender addresses with this access key and no longer
with an AWS role of the server. Besides sending, the key needs the permissions
`ses:CreateCustomVerificationEmailTemplate`,
`ses:DeleteCustomVerificationEmailTemplate` and
`ses:SendCustomVerificationEmail`.

### 0.5.8

The update changes stored data of anonymous polls: their answers are written
anew in random order, without the times they had, and the personal link is
removed from the stored emails of these polls. No answer is lost or changed.
The migration cannot be undone. Backups made before the update still hold the
old form; they age out with your retention.

Anonymous polls show their counts only after they are closed and only with at
least three answers, also polls that are already running or closed. A closed
anonymous poll with fewer answers no longer shows numbers. The same applies to
a single option that fewer than three people have answered.

Anonymous polls no longer take a limit of places. A poll that has one keeps it
until it is removed, and says what it can reveal. Remove the limit from such a
draft before you open it.

Before going back to an earlier version, make sure that no email of an
anonymous poll is still waiting to be sent: earlier versions would send a
placeholder instead of the personal link. Or restore the backup made before the
update.

### 0.5.0

The update adds indexes on `poll_notifications.message_id` and `tokens` and
the column `events_registrations.message_id`. The columns for the link of an event and for
the earlier state in its history become `text`. Rolling this back is refused while longer values exist. Sign-ups that still wait for their
confirmation are linked to the confirmation email.

A negative `MESSAGE_RETENTION_DAYS` now stops the application at start. Set it
to zero or a positive number of days before the update.

New: `SMTP_MAX_CONNECTIONS` limits the SMTP connections the instance holds open at the same time. The default is 3, allowed are 1 to 5 (before, up to 100 delivery jobs ran in parallel). A large campaign is sent a little slower, but mail servers with a low limit per client no longer refuse connections. Set a higher value if your mail server allows it.

If you use the Mailpit add-on, update `deploy/compose.mailpit.yaml` together
with the image.

A new installation now needs `KEILA_PASSWORD` for its first start; it no longer
prints a generated password to the log. Installations that already have data are
not affected. With `URL_SCHEMA=https` the session cookie is now only sent over
HTTPS.

Registration now accepts first and last names of up to 50 characters, as
contacts do. A confirmation link for a longer name that was sent before the
update fails; the person has to register again.

The application in the container no longer runs as root. It runs as the user
with the number 1001. At every start the container hands the files in
`USER_CONTENT_DIR` to this user and then drops its rights. The existing
`uploads` volume needs no manual step.

- The Erlang node of the application only listens inside its own container.
  `docker compose exec eventletter /opt/app/bin/keila rpc` works as before.
- If you mount a folder of the host there instead of a volume, its files now
  belong to the user 1001.
- Files that you copy into the folder while the application runs are handed
  over at the next start. The restore steps in [backup.md](backup.md) stay as
  they are.
- If other files of the container are mounted read-only into the application,
  for example a certificate or a status file, the user 1001 has to be able to
  read them.
- If you start the image with your own `--user`, the container changes no
  files. Make sure that user can write to `USER_CONTENT_DIR`.

Also in this version:

- Confirmation and withdrawal links of forms work only after a click on the
  page that opens, also links in emails that were already sent.
- A public form without double opt-in no longer overwrites stored values of an
  existing contact and no longer reactivates one that unsubscribed. Use double
  opt-in if people should be able to change their data or sign up again.
- A segment cannot be deleted while a campaign that is not sent yet, also one
  in the trash, uses it. The API answers `segment_in_use`.
- If you send with Amazon SES, set `SES_SNS_TOPIC_ARNS` to your own SNS topics.
  See [configuration.md](configuration.md).
- A `SECRET_KEY_BASE` with fewer than 64 characters now stops the
  application at start. Such a key never worked for signing in.
- `TRASH_DAYS` now has to be a positive number of days if it is set.
- Creating an API key or an instance key and signing in as another user ask for
  the password again.

### 0.4.6

- The update creates two indexes on the participant lists of events and polls.
  With large lists this can take a while. They are built without blocking
  writes.

### 0.4.5

- **This update removes data for good.** Who opened or clicked is now stored for
  90 days. Older entries are reduced to numbers per campaign and link. The job
  runs for the first time at 03:15 UTC, at the earliest 24 hours after the
  update. Before that you can set a longer period, up to 365 days, under
  Project, Settings, Data. Make a backup first. Segments that filter for opened
  or clicked no longer find contacts whose entries were removed.
- Links and images in emails that were sent before 0.4.3 still work, but opens
  and clicks are no longer recorded for them.
- Emails that the SMTP server refuses with a 4xx reply are now tried again for
  about a day. A campaign stays in sending until then.
- Keys of the whole instance are new and off unless you set
  `ADMIN_API_ENABLED=true` ([admin-api.md](admin-api.md)). Nothing to do
  otherwise. The update adds one table; to go back, the table can stay.
- `/health/live` and `/health/ready` answer without a key and say only yes or
  no. `HEALTH_ENDPOINTS=off` switches them off. If you take over the new compose
  file, set `HEALTH_ENDPOINTS` to `all` or `live`, or remove its health check.
- Sending of the whole instance can now be held. Nothing changes until someone
  does it or `SENDING_START_HELD=true` is set. The update adds one table,
  `operations_sending`.
- A maintenance mode is new. Nothing changes until someone switches it on. The
  update adds one table.
- The update adds two indexes on the stored emails. With many stored emails it
  can take a few minutes.

### 0.4.4

- The update removes the remarks in polls that belong to contacts deleted
  earlier. This cannot be undone. Make a backup first if you still need one of
  these remarks.
- Deleting a contact now removes the remarks of this person in polls.
- The new setting `CRON_OFFSET_MINUTES` needs no action. Without it the timed
  jobs run as before.
- A project can now count clicks per link without knowing who clicked (tab
  "Data" of the project settings). It stays off unless someone chooses it. The
  API field `do_not_track: true` keeps a campaign out of the count. Before you
  switch it on, read what to set up on your web server in
  [operator-duties.md](operator-duties.md#counting-clicks-in-newsletters).
- The update changes stored data once. Until now every campaign carried
  `tracking: off`. This value is removed, so that campaigns follow the setting of
  their project. This also applies to an `off` that was set through the API. Set
  it again where a campaign must never be counted.

### 0.4.3

- New API keys only read unless more is chosen and expire after 90 days
  ([api.md](api.md)). Keys that exist are not changed. Choose the rights your
  script needs when you create a key.
- Security release, please update soon.
- Recommended: after the update, change the password of your SMTP senders and
  enter the new one under **Senders**, above all if other people have access to
  your projects.
- Emails sent after the update carry no tracking pixel and no rewritten links,
  also in existing projects. Opens and clicks of earlier campaigns stay in the
  statistics. The setting "Enable click/open tracking" is gone, and the API
  field `do_not_track` has no effect any more.
- Wait until no email is waiting to be sent before you update. Entries from
  before the update that have no recipient address yet are otherwise marked as
  failed.
- If you use the backup script, copy the new `ops/backup.sh` to your server.
- Without `CAPTCHA_SITE_KEY` and `CAPTCHA_SECRET_KEY` there is now no captcha
  check at all, also on forms that require one. If anyone can register an
  account on your instance (`DISABLE_REGISTRATION` is not `true`), set real
  keys or close the registration.

### 0.4.2

- Security release, please update soon. No new settings and no migration.
- Save open work before you update. A page of an editor that is open during the
  update is left once: signed-in users land on the list of projects, everybody
  else on the sign-in page.

### 0.4.1

- **Backup first.** Six migrations run; they add columns and tables.
- **Fill in the privacy settings of each project** under **Settings**,
  **Privacy** (controller, address, email, supervisory authority, purpose of
  the organisation) before you open a registration. Registrations that are open
  now close until you do. The controller and the link to the privacy policy
  moved there from **Data**.
- Registrations are deleted 3 months after the event unless you set another
  time. Set `BACKUP_KEEP_DAYS` to the value of your backup script (default 7);
  the privacy notice says that deleted data are overwritten after that time.
- Public registration is off for every event until somebody turns it on. It is
  a form that anyone can reach and that sends an email to the address entered.
  The instance limits these emails per hour and day, and the log names a limit
  that was hit.
- **Set `TRUSTED_PROXIES` if a proxy stands in front of the app.** Without it
  the address of a visitor is unknown, the limit of 30 forms per visitor and
  hour does not apply, and the log says so. The other limits still apply.
- Contacts that exist only because of a registration are left out of emails to
  all contacts. They are in a contact group of their event. If such a person
  agrees to get your other emails, open the contact, remove
  `"registration_only": "yes"` from the field **Data** and save.
- Once an hour the server removes expired registrations.
- **The first administrator reads "Important notes before the start" once.**
  After the update the page appears at the next click, and every screen of an
  administrator leads there until it is acknowledged. It adds no terms of use.
  Other users and public pages are not affected. One migration adds the table
  that stores the acknowledgement.
- Optional: your own terms of use for new accounts. Put them in
  `terms/terms.md` next to `compose.yaml` (the compose file mounts the folder),
  or set `TERMS_FILE`. Without the file nothing changes. Add `./terms:/terms:ro`
  and `TERMS_FILE: /terms/terms.md` to a compose file you copied earlier. See
  [operator-duties.md](operator-duties.md).
- Add `BACKUP_KEEP_DAYS` and `SOURCE_CODE_URL` to the `environment` of a
  compose file you copied earlier, as in `deploy/compose.yaml`; the new file
  passes them on.

### 0.4.0

- **Backup first.** One migration runs; it adds columns and lets an option be
  without a date.
- The migration cannot be undone once a poll has options without a date
  (votes and choices). To go back to 0.3.x, restore the backup.

### 0.3.18

- **Backup first.** One migration runs; it only adds a table.
- Everybody who is a member of a project stays responsible. Before you give
  members a role with fewer rights, check their API keys: a key works only as
  long as its owner is responsible.

### 0.3.17

No new settings and no migration.

- Markdown is rendered with another library. Check a campaign that uses
  attribute lists (`{: .class}`) before you send it again: they now appear as
  text.
- Layouts and emails that exist keep the line "Powered by Keila" if they have
  it. Remove it in the layout or email if you do not want it.

### 0.3.16

- **Backup first.** One migration runs; it only adds columns and a table.
- **Set `EXPORTS=full` if you download participant lists, poll results or the
  ZIP file of a project.** Without it these downloads are off. With
  `deploy/compose.yaml`, put the line into `.env` and take over the new
  `compose.yaml`, which passes the variable to the app.
- The interface offers a PDF for the records for sent emails, events, date
  polls and dossiers. It works without any setting and names no recipient.

### 0.3.15

- **Backup first.** No migration runs.
- Nothing is required besides the restart. This version only fixes the menu
  and the start page on phones.

### 0.3.14

- **Backup first.** No migration runs.
- There is no image of 0.3.13. Update from 0.3.12 straight to this version.
- Nothing is required besides the restart.
- The interface has a new look and can be light or dark. It follows the
  setting of the device until a user picks "Light" or "Dark". Your theme
  stays in use. Without one, the accent colour is now green, also on the
  reply pages and forms, and buttons are rounder everywhere. Saving the theme
  of a project now asks for a contrast of at least 4.5:1 between an own text
  colour and the accent colour.
- Once a day the server now asks `api.github.com` for new releases of
  EventLetter and tells administrators about them. Set
  `DISABLE_UPDATE_CHECK=true` if your server must not do that. If you use the
  compose file of the repository, take over the new variable.

### 0.3.12

- **Backup first.** One migration runs on the first start:
  `20261226090000_campaign_groups_add_events_and_polls` adds the tables that
  put events and date polls into dossiers and changes no data.
- Nothing else is required besides the restart.
- The signature and the footer text of the project settings now also end the
  emails of events and date polls that use no template of their own. Check
  the settings of your projects if you do not want that.

### 0.3.11

- **Backup first.** No migration runs.
- Nothing is required besides the restart.

### 0.3.10

- **Backup first.** Three migrations run on the first start.
  `20261223090000_project_settings_create` adds the table
  `project_settings`, `20261224090000_user_passkeys_create` the table
  `user_passkeys`, and
  `20261225090000_project_settings_add_sending_and_appointments` adds columns
  to `project_settings`. No data is changed.
- Nothing else is required besides the restart.
- Optional: for the page "Backups", run `ops/backup.sh` from cron and take
  over the mount and `BACKUP_STATUS_FILE` from `deploy/compose.yaml`
  ([backup.md](backup.md)).
- Optional, for a demo instance only: `DEMO_MODE` and the files in
  `deploy/demo/` ([demo.md](demo.md)). Never set `DEMO_MODE` on an instance
  with real data.

### 0.3.9

- Sessions are extended while they are used, and the sign-in page has a
  box "Stay signed in on this device" (checked by default, 14 days).
  Optional: `SESSION_DAYS` and `SESSION_MAX_DAYS` change the lengths
  ([configuration.md](configuration.md)). Sessions from before the update
  keep working and end at the latest 30 days after they started.

### 0.3.8

- **Backup first.** Three migrations run on the first start.
  `20261220090000_campaign_groups_create` adds the tables
  `campaign_groups` and `campaign_group_members` and changes no data.
  `20261221090000_user_seen_versions_create` adds the table
  `user_seen_versions` and marks all existing users as having seen 0.3.7,
  so the "What's new" window of this release opens once for them
  ([whats-new.md](whats-new.md)).
  `20261222090000_login_throttles_create` adds the table `login_throttles`
  for the brake for wrong passwords.
- Optional: `TRUSTED_PROXIES` names the reverse proxy whose
  `X-Forwarded-For` header is trusted, so that wrong passwords are also
  counted per IP address ([configuration.md](configuration.md)).

### 0.3.7

- **Backup first.** One migration runs on the first start
  (`20261218090000_participants_add_delivery_failed_at`). It adds the columns
  `delivery_failed_at` and `delivery_failed_by` to event and poll
  participants and changes no data.
- Every email gets the header `X-Eventletter-Message` with the id of its
  message. Nothing to configure.
- SMTP senders have a button **Check connection**. It only connects to the
  ports 25, 465, 587 and 2525. Nothing to configure.
- **Backup first** also for the trash: a second migration
  (`20261219090000_trash_entries_create`) adds the table `trash_entries` and
  changes no data. From then on deleted contacts, campaigns, event drafts and
  date poll drafts stay in that table for 30 days, so the database and its
  backups keep them that long. A daily job at 02:45 removes expired entries.
  Nothing to configure.

### 0.3.6

- **Backup first.** One migration runs on the first start
  (`20261217090000_participants_revoke_links_on_contact_delete`). It adds a
  database trigger that raises the link version of event and poll
  participants when their contact is deleted, and raises it once for
  participants whose contact was already deleted. Their old personal links
  stop working; nothing else changes.
- Changing the password in the account settings now asks for the current
  password, and with two-factor sign-in on also for a code. Tell your users
  if they change passwords often.
- Passwords, codes and link tokens in request parameters appear as
  `[FILTERED]` in the log. The path of a request is still logged; personal
  event and poll links can appear in access logs (see
  [two-factor.md](two-factor.md#logs)).
- Unfinished two-factor setups from before the update cannot be finished;
  users start the setup again.
- Reply and answer pages that were open during the update show a notice
  after the next click and have to be saved again.
- The API refuses a change of `reply_mode` after the invitations were sent
  with a validation error (`400`). Before, the field was ignored. Scripts
  that send the whole event on every update keep working as long as they
  send the current value.
- In date polls, the day and time of a date with answers can no longer be
  changed. Organisers add a new date instead.
- Users who lost their phone can now set up a new authenticator entry
  themselves with their password and a recovery code, also with
  `TWO_FACTOR=required`. The reset command is only needed when no recovery
  code is left.

### 0.3.5

- **Backup first.** One migration runs on the first start.
- The migration adds the tables `user_second_factors` and
  `user_recovery_codes` for two-factor sign-in ([two-factor.md](two-factor.md)).
  It runs on start and changes no existing data.
- Two-factor sign-in is optional; nothing changes for users who do not turn
  it on. New variable `TWO_FACTOR` (`optional`, `required` or `off`,
  default `optional`, see [configuration.md](configuration.md)). If you
  use your own Compose file, add `TWO_FACTOR` to its `environment` section.
- Operators can remove the second factor of one account with
  `Keila.TwoFactor.Release.reset("<email>")` ([two-factor.md](two-factor.md)).
- The second factors are encrypted with a key derived from
  `SECRET_KEY_BASE`. Keep `SECRET_KEY_BASE` unchanged, also when you restore
  a backup, or users have to sign in with a recovery code and set up the
  second factor again.
- Security updates of Elixir packages (Phoenix, Plug, LiveView, Ecto and
  others) are part of the image; nothing to do.
- Before you set `TWO_FACTOR=required`, let every user turn the second factor
  on first. In the required mode, whoever signs in first with a password sets
  up the second factor of an account that has none.

### 0.3.4

- No new migrations, no new variables. Replace the image version and restart.
- New API endpoints for event types and events ([api.md](api.md)). Existing
  API keys work with them; a key gives full access to its project.

### 0.3.3

- No new migrations, no new variables. Replace the image version and restart.
- Date polls: the new-poll screen is one page now; the earlier steps still
  work. A poll whose date is chosen again tells the invitees about the change.
- Updated JavaScript packages (security fixes) are part of the image.

### 0.3.2

- **Backup first.** Six migrations run on the first start: group messages for
  events (`events_messages`, plus a link from event files to the message),
  notifications of date polls, campaign templates and their files, sending
  a campaign again to more recipients, and remarks and entered answers of date
  polls. They add tables and columns only.
- **`POLLS_ENABLED` is gone.** Date polls are always available. Remove the
  variable from `.env`; it is ignored.
- No new variables are needed.
- Optional: campaign drafts that you kept as templates can be turned into
  campaign templates, from **Campaign templates, From drafts** or on the command
  line, see [Campaign and event templates](content-templates.md).
- The menu has new entries (campaign templates, event templates). Keila's
  "Templates" are called "Layouts" in the interface; nothing is renamed in the
  database or in the REST API.

## Rolling back

Migrations can change the database in a way an older version cannot read.
To roll back, restore the backup taken before the upgrade, then set the old
version in `.env` and start again. Changing only the image version back is not
enough.
