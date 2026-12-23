# Troubleshooting

Start with the log. Most problems show up there with a clear message:

```sh
docker compose ps
docker compose logs --tail 200 eventletter
```

Set `LOG_LEVEL=debug` for more detail while you look for a problem, and back
to `info` afterwards.

## The container does not start

| Symptom in the log | Cause and fix |
|---|---|
| `environment variable ... is missing` | A required variable is empty, see [Configuration](configuration.md#required). The Compose file also stops early with `set ... in .env` |
| Connection to the database refused | The database is not ready or `POSTGRES_PASSWORD` changed after the first start. The password is stored in the database volume at the first start; change it in PostgreSQL as well, or keep the old one |
| An error about the length of `secret_key_base` | `SECRET_KEY_BASE` needs at least 64 characters |
| `TWO_FACTOR must be optional, required or off` | Fix the value of `TWO_FACTOR` in `.env`, see [Configuration](configuration.md#sign-in-and-sessions) |
| `SESSION_DAYS must be a number of days from 1 to 30` (or `SESSION_MAX_DAYS`) | Set a whole number from 1 to 30 in `.env`, or remove the line for the default |

## Two-factor sign-in

- **A user lost the phone:** the user signs in with a recovery code and sets
  up a new entry on the two-factor page with the password and another
  recovery code, also with `TWO_FACTOR=required`.
- **Phone and recovery codes are lost:** remove the second factor with the
  reset command in [two-factor.md](two-factor.md#reset-for-a-user).
- **Codes are always wrong:** the clock of the phone or the server is off by
  more than 30 seconds. Turn on automatic time on the phone; check the time
  on the server with `date -u`.
- **All codes stopped working after a restore or a move:** `SECRET_KEY_BASE`
  changed. Put the old value back, or let users sign in with a recovery code
  and set up a new entry with the password and another recovery code.
- **"Too many wrong codes":** wait 15 minutes. The user got an email about
  it.

## The site is not reachable

- **502 or 504 from the reverse proxy:** check that the container runs and
  listens on `127.0.0.1:${HOST_PORT}` (default 4000):
  `curl -I http://127.0.0.1:4000` on the server.
- **Links in emails point to `localhost` or `http`:** set `URL_HOST`, and keep
  `URL_SCHEMA=https` and `URL_PORT=443` behind a TLS proxy.
- **Editors, contact import or adding a sender do not react at an IP address
  or a second name:** list that address in `URL_ADDITIONAL_ORIGINS`
  ([further addresses](configuration.md#further-addresses)).
- **The editor keeps reconnecting** or buttons react only after a reload: the
  proxy does not pass WebSockets. Add the `Upgrade` and `Connection` headers
  from the [installation guide](installation.md#4-reverse-proxy).
- **Uploads of PDF files or logos fail with 413:** raise
  `client_max_body_size` in nginx (20 MB in the examples).

## Emails

- **No sign-in or password reset email:** the system emails use the
  `MAILER_SMTP_*` variables, not the senders of the projects. Look for SMTP
  errors in the log. Port 465 needs `MAILER_SMTP_TLS_MODE=tls`; port 587 uses
  STARTTLS.
- **Test email fails in the campaign editor:** the editor shows the answer of
  the mail server, for example a failed login. Check the sender settings of
  the project.
- **Emails land in spam:** check SPF, DKIM and DMARC of the sender domain (see
  [Configuration](configuration.md#sender-domain)). Send from a subdomain that
  is only used for EventLetter, and keep the content free of large images and
  shortened links.
- **Nothing arrives on a test instance:** with the Mailpit override all emails
  go to Mailpit on purpose. Open its web interface through an SSH tunnel.

## Events

- **Reminders are not sent:** a job checks the rules every 15 minutes. A
  reminder goes only to people who were invited, only before the start or the
  deadline, and only once per rule and person. Check that the rule is not
  switched off for this event.
- **New dates of a series do not appear:** dates are created by a daily job
  up to the horizon of the series. Check the series page for skipped dates.
- **A participant says the reply link does not work:** the link may have been
  revoked, or the reply deadline has passed. Enter the reply on the event page,
  or revoke the link and send a new one.
- **"Too many requests" on a reply page:** the reply pages limit requests per
  participant and in total. Wait a minute and try again.
- **Times are off by an hour:** each event has its own time zone. Check it in
  the event form.
- **The CSV export button is missing:** the export of participants is limited
  to instance administrators, because Keila has no project roles.

## Theme

- **Logo or font file is ignored:** the path in `THEME_LOGO_FILE`, `THEME_LOGO_DARK_FILE`,
  `THEME_HEADING_FONT_FILE` or `THEME_BODY_FONT_FILE` must exist inside the
  container. Mount the file read-only and open `/theme/logo` of your instance
  in the browser: a "not found" means the file cannot be read. Logos must be
  PNG or SVG, fonts WOFF2. Invalid colours are ignored.
- **Old logo still shows:** reload without cache; browsers keep logos and
  favicons for a while.

## Links stopped working after a change

`HASHID_SALT` and `SECRET_KEY_BASE` are used to build the ids and signatures
in links. If one of them changes, existing reply links, answer links and
public links no longer match. Restore the old values.

## After an upgrade

Migrations run on start; read the log for errors. If the new version does not
start, restore the backup taken before the upgrade and start the previous
version, see [Upgrading](upgrading.md#rolling-back).

## Still stuck

Search the [issues](https://github.com/TS-LU/eventletter/issues) or open a new
one with the version, what you did, what you expected and the relevant log
lines. Remove email addresses, names and secrets from the log first. Report
security problems as described in [SECURITY.md](../SECURITY.md).
