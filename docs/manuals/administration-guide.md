# Administration guide

**English** · [Deutsch](de/administrationshandbuch.md) · [Français](fr/guide-d-administration.md)

For the person who runs an EventLetter instance: accounts, sending, updates,
backups, security and monitoring. Set the instance up first with the
[Installation guide](installation-guide.md).

Other manuals: [User guide](user-guide.md)

## 1. Duties and responsibility

You are the operator. EventLetter makes no claim that an instance complies
with the GDPR. Typical duties are a record of processing activities, contracts
with processors (hosting, email service), your own privacy policy, security of
the server and a plan for data breaches. Read
[What you remain responsible for](../operator-duties.md) and enter your
privacy policy under **Settings**, **Privacy** of each project.

## 2. Accounts, projects and roles

- Administrators of the instance create accounts under **Users** and projects
  for each group. Keep contacts that a group must not see in a project of their own.
- With `DISABLE_REGISTRATION=true` nobody can register by themselves.
- Each project member has one of four roles: Responsible, Editing, Helping,
  Reading ([Roles](../roles.md)). A member without a chosen role is responsible.
- Protect accounts with two-factor sign-in or passkeys. `TWO_FACTOR` is
  `optional`, `required` or `off`
  ([Two-factor sign-in](../two-factor.md), [Configuration](../configuration.md#sign-in-and-sessions)).
  The same page shows how to reset the second factor of a user.
- A passkey can also sign in on its own, without email address and password
  ([details](../two-factor.md#sign-in-with-a-passkey-alone)). A new password
  does not remove passkeys; after a password reset the page lists them, each
  with a button to remove it.

## 3. Configuration

Everything is set with environment variables in `.env`
([Configuration](../configuration.md)). After a change, run
`docker compose up -d` again. The most important groups:

| Topic | Where |
|---|---|
| Domain, registration, update check | [Instance](../configuration.md#instance) |
| System emails | [System email (SMTP)](../configuration.md#system-email-smtp) |
| Sending speed and connections | [Sending](../configuration.md#sending) |
| Sender domain with SPF, DKIM, DMARC | [Sender domain](../configuration.md#sender-domain) |
| Spam protection for forms | [Spam protection for forms](../configuration.md#spam-protection-for-forms) |
| Logo, colours, fonts | [Theme](../configuration.md#theme), [Theming](../theming.md) |
| Events and polls | [Events and polls](../configuration.md#events-and-polls) |

## 4. Email sending

- Campaigns go out through the senders of a project, system emails through the
  `MAILER_SMTP_*` server.
- Check every sender with a test email, also on a phone.
- Large campaigns are sent slowly on purpose: `SMTP_MAX_CONNECTIONS` limits the
  open connections (default 3, allowed 1 to 5). Raise it only if your mail
  server allows it.
- Delivery problems and bounces: [Email delivery](../events.md#email-delivery)
  and [Troubleshooting](../troubleshooting.md#emails).

## 5. Updates

1. Read the [changelog](../../CHANGELOG.md) and the notes of every version
   between yours and the new one ([Upgrading](../upgrading.md)).
2. Make a backup and check that it is complete.
3. Set `EVENTLETTER_VERSION` in `.env`, then:

   ```sh
   docker compose pull
   docker compose up -d
   docker compose logs -f eventletter
   ```

Migrations run on start. Administrators see a note when a newer version is out
(turn the daily check off with `DISABLE_UPDATE_CHECK=true`).

**Rolling back:** restore the backup taken before the update and set the old
version. Changing only the image version back is not enough
([Rolling back](../upgrading.md#rolling-back)).

## 6. Backup and restore

Back up the database, the uploads volume and, separately, the `.env` file with
`SECRET_KEY_BASE`. The script `ops/backup.sh` does this, keeps
`BACKUP_KEEP_DAYS` days and writes a status file that the page **Backups**
shows (**Account and info**). Run it from cron, copy the backups off the
server, store them encrypted and test a restore at least once
([Backup and restore](../backup.md)). After an update, take over the script of
the new version.

Administrators can also download the latest backup on the page **Backups**,
encrypted with your public key. This is off until you set it up
([Download in the browser](../backup.md#download-in-the-browser)). The page asks
for the password again, allows three downloads per hour, emails every
administrator and keeps a log for 12 months.

A restore brings back answers of open date polls that were deleted meanwhile.
Repeat those deletions before you start the application
([Open date polls after a restore](../backup.md#open-date-polls-after-a-restore)).

## 7. Security

- Serve only over HTTPS and keep the server updated.
- Enter your reverse proxy in `TRUSTED_PROXIES`
  ([Configuration](../configuration.md#sign-in-and-sessions)). Without it the
  limit for wrong passwords works per email address only. With it the limits
  also count per IP address, an IPv6 address with its whole /64 network.
- Keep `SECRET_KEY_BASE` secret. Restore with the same value, or users with
  two-factor sign-in must use a recovery code.
- Keys of the instance (monitoring, operation) are separate from project keys
  ([Instance keys](../admin-api.md)). Give each key the fewest rights it needs.
- Lists of people leave the system only where the instance and the project
  allow it ([Exports](../exports.md)).
- Counting clicks and the keys of the instance:
  [What you remain responsible for](../operator-duties.md#counting-clicks-in-newsletters).
- Comparing date polls with one's own calendar is off until you set
  `POLLS_CALENDAR_CHECK=true`; the server then fetches addresses that people
  type in. Do first what
  [Comparing with a calendar](../operator-duties.md#comparing-with-a-calendar)
  lists.

## 8. Monitoring and operation

With `ADMIN_API_ENABLED=true` the interface for instance keys offers status,
monitoring, stopping all sending and a maintenance mode
([Instance keys](../admin-api.md)). Let cron or your monitoring report every
exit code other than 0 of the backup script. The log is the first place to
look: `docker compose logs --tail 200 eventletter`.

## 9. Trash and data

Deleted contacts, campaigns, polls and drafts stay in the [trash](../trash.md) for 30
days. `MESSAGE_RETENTION_DAYS` (default 30) sets after how many days the text of
sent and failed messages is deleted; counts and statistics stay.
The names and answers of polls are deleted after the period that each project
sets under **Project settings → Data** ([how long answers are
kept](../polls.md#how-long-answers-are-kept)). New projects start with 12 months.
**Projects that existed before this setting have no period:** ask the people
responsible to set one.
For a person who asks for their data, see [Exports](../exports.md).

## 10. Troubleshooting

[Troubleshooting](../troubleshooting.md) lists symptoms and fixes: container
does not start, site not reachable, emails, events, theme, links that stopped
working, after an upgrade.
