# Installation

This guide sets up EventLetter with Docker Compose and PostgreSQL on a Linux
server. It takes about 30 minutes if DNS and an SMTP service are ready.
For a quick look without a server, see [Development setup](development.md).
On Proxmox VE, [one command](installation-proxmox.md) does all of this.
For a NAS see [Synology](installation-synology.md) and [QNAP](installation-qnap.md).

## Requirements

- A Linux server with Docker Engine and Docker Compose v2
- At least 1 GB of free RAM and 5 GB of disk space
- A domain or subdomain for EventLetter, for example `events.example.org`
- A reverse proxy with TLS (nginx, Caddy, Apache, Plesk, Traefik)
- An SMTP service for sending, ideally on its own sender subdomain

## 1. Get the files

```sh
mkdir eventletter && cd eventletter
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/compose.yaml
curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/.env.example -o .env
chmod 600 .env
```

The first administrator reads a page "Important notes before the start" after
the first sign-in. It lists what you take on by running an instance (see
[operator-duties.md](operator-duties.md)); it adds no terms of use.

## 2. Configure

Edit `.env`. At least set:

| Variable | Value |
|---|---|
| `EVENTLETTER_VERSION` | The latest [release](https://github.com/TS-LU/eventletter/releases), for example `0.10.0` |
| `URL_HOST` | Your domain, for example `events.example.org` |
| `SECRET_KEY_BASE` | Random value, create with `openssl rand -base64 64 \| tr -d '\n'` |
| `POSTGRES_PASSWORD` | Random value, create with `openssl rand -hex 24` |
| `KEILA_USER` | Email address of the first administrator |
| `KEILA_PASSWORD` | Strong initial administrator password of at least ten characters |
| `MAILER_SMTP_*` | Your SMTP service, see [configuration](configuration.md) |

Keep `.env` out of version control and backups that others can read.

## 3. Start

```sh
docker compose up -d
docker compose logs -f eventletter
```

After the first successful start, remove `KEILA_PASSWORD` from the configuration.

The container listens on `127.0.0.1:4000` only. It is not reachable from the
internet until you configure the reverse proxy.

## 4. Reverse proxy

Forward HTTPS traffic for your domain to `http://127.0.0.1:4000`.
WebSockets must be passed through, because the editor uses live connections.

nginx example:

```nginx
location / {
    proxy_pass http://127.0.0.1:4000;
    proxy_http_version 1.1;
    proxy_read_timeout 300s;
    client_max_body_size 20m;
    proxy_set_header Upgrade $http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_set_header Host $host;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
}
```

Caddy example:

```
events.example.org {
    reverse_proxy 127.0.0.1:4000
}
```

### Plesk

Plesk needs a few more settings than the examples above: the subdomain without
PHP, a certificate, a regular-expression `location` in the additional nginx
directives, and no competing rule of the Docker extension. The full
step-by-step guide is [Installation on a server with Plesk](installation-plesk.md).

We recommend that the proxy also sends `Strict-Transport-Security`, so that
browsers only use HTTPS for your domain, for example in nginx:

```nginx
add_header Strict-Transport-Security "max-age=31536000" always;
```

## 5. First login

Open `https://<your domain>`, sign in with the administrator account, create a
project and add a sender. Send a test email to yourself before you import contacts.

Then, in this order:

1. Under **Theme**, set the logo, colours and name of your organisation
   ([Theming](theming.md)).
2. Import contacts from a CSV file and create segments, for example "Board" or
   "All members".
3. Create an event type, for example "Monthly meeting", with its reply mode and
   reminders ([Events](events.md)).
4. Read [Tips](tips.md) before the first real invitation.

If something does not work, see [Troubleshooting](troubleshooting.md).

### Set up a project from the command line

When you set up an instance for someone else, you can create the first project
and its responsible person without open registration and without email. Start
EventLetter once, then run:

```sh
echo '{"email":"owner@example.org","project_name":"Sample Club"}' \
  | docker compose exec -T eventletter /opt/app/bin/keila eval "Keila.Setup.run()"
```

The last line of the output is JSON with `password_link`. The link sets the
password and is valid for one day. Running the command again with the same input
changes nothing and prints a new link. The command refuses once the instance has
another project.

Campaigns are sent through a sender of the project, not through the mail server
of the `MAILER_SMTP_` variables. Add `sender` to the input to create the first
one:

```json
{
  "email": "owner@example.org",
  "project_name": "Sample Club",
  "sender": {
    "from_email": "news@example.org",
    "smtp_relay": "smtp.example.org",
    "smtp_port": 587,
    "smtp_tls_mode": "starttls",
    "smtp_username": "…",
    "smtp_password": "…"
  }
}
```

`smtp_tls_mode` is `tls`, `starttls` or `none`. `from_name` and
`reply_to_email` are optional; without `from_name` the sender carries the name
of the project. A sender with this address that exists already keeps its
settings, and the command refuses a second address. Put the input in a file that
only you can read and pipe it in, so that the password does not end up in the
history of your shell.

## Test instance without real email

For a test instance, use an image supporting `EVENTLETTER_MAILPIT` together
with the matching `deploy/compose.mailpit.yaml` override. It routes both
project and system email to [Mailpit](https://mailpit.axllent.org/).
Older images only redirect system email. Use invented contacts and no
external sender credentials. Set `MAILPIT_UI_AUTH` (`user:password`)
in `.env`, then start with both files:

```sh
docker compose -f compose.yaml -f compose.mailpit.yaml up -d
```

The Mailpit web UI listens on `127.0.0.1:8025` only. Open it through an SSH tunnel:

```sh
ssh -L 8025:127.0.0.1:8025 <server>
```

Then browse to `http://127.0.0.1:8025`.

## Build the image yourself

```sh
git clone https://github.com/TS-LU/eventletter.git
cd eventletter
docker build -f ops/Dockerfile -t eventletter:local .
```

Then set `image: eventletter:local` in `compose.yaml`.
