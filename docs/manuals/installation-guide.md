# Installation guide

**English** · [Deutsch](de/installationshandbuch.md) · [Français](fr/guide-d-installation.md)

This guide takes you from an empty Linux server to a running EventLetter
instance. It collects the steps in one place; the pages it links to hold the
details. Plan for about 30 minutes if DNS and an SMTP service are ready.

Other manuals: [Administration guide](administration-guide.md) ·
[User guide](user-guide.md)

## 1. What you need

| What | Notes |
|---|---|
| A Linux server | Docker Engine and Docker Compose v2, at least 1 GB of free RAM and 5 GB of disk space |
| A domain or subdomain | For example `events.example.org`, pointing to the server |
| A reverse proxy with TLS | nginx, Caddy, Apache, Traefik or Plesk. The container listens on `127.0.0.1:4000` only |
| An SMTP service | For system emails and for sending. Ideally on its own sender subdomain such as `mail.example.org` |

EventLetter runs from the public container image `ghcr.io/ts-lu/eventletter`
with PostgreSQL. No other software is needed on the server.

## 2. Get the files

```sh
mkdir eventletter && cd eventletter
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/compose.yaml
curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/.env.example -o .env
chmod 600 .env
```

## 3. Configure

Edit `.env`. At least set:

| Variable | Value |
|---|---|
| `EVENTLETTER_VERSION` | The latest [release](https://github.com/TS-LU/eventletter/releases) |
| `URL_HOST` | Your domain |
| `SECRET_KEY_BASE` | `openssl rand -base64 64 \| tr -d '\n'` |
| `POSTGRES_PASSWORD` | `openssl rand -hex 24` |
| `KEILA_USER` | Email address of the first administrator |
| `KEILA_PASSWORD` | Initial password, at least ten characters |
| `MAILER_SMTP_*` | Your SMTP service |

Keep `.env` out of version control and out of backups that others can read.
All variables are described in [Configuration](../configuration.md).

## 4. Start

```sh
docker compose up -d
docker compose logs -f eventletter
```

After the first successful start, remove `KEILA_PASSWORD` from `.env`.

## 5. Reverse proxy and TLS

Forward HTTPS traffic for your domain to `http://127.0.0.1:4000` and pass
WebSockets through, because the editor uses live connections. Send the header
`Strict-Transport-Security` once everything works over HTTPS. Examples for
nginx and Plesk are in [Installation](../installation.md#4-reverse-proxy) and
[Installation with Plesk](../installation-plesk.md).

## 6. First sign-in

1. Open `https://<your domain>` and sign in with the administrator account.
2. Read the page **Important notes before the start**. It lists what you take
   on as operator ([What you remain responsible for](../operator-duties.md)).
3. Create a project and add a sender. Send a test email to yourself before you
   import any contacts.
4. Under **Theme**, set logo, colours and name ([Theming](../theming.md)).
5. Turn on two-factor sign-in for administrators
   ([Two-factor sign-in](../two-factor.md)).

To set up an instance for someone else without open registration or email, see
[Set up a project from the command line](../installation.md#set-up-a-project-from-the-command-line).

## 7. Try it without sending real email

For a test instance, use the Mailpit add-on: every email lands in Mailpit and
nothing reaches real people. Use invented contacts, never a copy of the member
list. See [Test instance without real email](../installation.md#test-instance-without-real-email).

## 8. Before the first real email

- Set up SPF, DKIM and DMARC for the sender domain
  ([Sender domain](../configuration.md#sender-domain)).
- Set `DISABLE_REGISTRATION=true` so that only the administrator creates accounts.
- Set up the backup and test a restore once ([Backup and restore](../backup.md)).
- Read the [Tips](../tips.md).

## 9. Check the installation

- `docker compose ps` shows the services as running.
- The page opens over HTTPS and the sign-in works.
- A test email arrives, with a valid signature in the mail program.
- Under **Account and info**, **Backups**, the last backup is shown once the
  backup script has run.

If something fails, see [Troubleshooting](../troubleshooting.md).

## Next

Continue with the [Administration guide](administration-guide.md).
