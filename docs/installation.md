# Installation

This guide sets up Eventletter with Docker Compose and PostgreSQL on a Linux
server. It takes about 30 minutes if DNS and an SMTP service are ready.
For a quick look without a server, see [Development setup](development.md).

## Requirements

- A Linux server with Docker Engine and Docker Compose v2
- At least 1 GB of free RAM and 5 GB of disk space
- A domain or subdomain for Eventletter, for example `events.example.org`
- A reverse proxy with TLS (nginx, Caddy, Apache, Plesk, Traefik)
- An SMTP service for sending, ideally on its own sender subdomain

## 1. Get the files

```sh
mkdir eventletter && cd eventletter
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/compose.yaml
curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/.env.example -o .env
chmod 600 .env
```

## 2. Configure

Edit `.env`. At least set:

| Variable | Value |
|---|---|
| `EVENTLETTER_VERSION` | The latest [release](https://github.com/TS-LU/eventletter/releases), for example `0.3.1` |
| `URL_HOST` | Your domain, for example `events.example.org` |
| `SECRET_KEY_BASE` | Random value, create with `openssl rand -base64 64 \| tr -d '\n'` |
| `POSTGRES_PASSWORD` | Random value, create with `openssl rand -hex 24` |
| `KEILA_USER` | Email address of the first administrator |
| `MAILER_SMTP_*` | Your SMTP service, see [configuration](configuration.md) |

Keep `.env` out of version control and backups that others can read.

## 3. Start

```sh
docker compose up -d
docker compose logs -f eventletter
```

If you did not set `KEILA_PASSWORD`, the first start prints a generated
password for the administrator in the log.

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

1. Create the subdomain without PHP and without a mail service.
2. Issue a Let's Encrypt certificate for it.
3. Add the directives under *Apache & nginx Settings → Additional nginx directives*.
   Plesk already defines `location /`, so use a regex location instead. It takes
   precedence over the prefix location:

   ```nginx
   location ~ ^/ {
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

   Plesk's `^~ /.well-known/acme-challenge/` location stays in place, so
   certificate renewal keeps working.
4. Do not add a Plesk Docker proxy rule as well. The two rules compete.
5. If Plesk manages DNS for the subdomain, it may create MX, SPF and DMARC
   records for it. Remove or disable them if you send through an external service.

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

## Test instance without real email

For a test instance, `deploy/compose.mailpit.yaml` adds a
[Mailpit](https://mailpit.axllent.org/) SMTP sink. Eventletter sends all mail to
Mailpit, so nothing leaves the server. Set `MAILPIT_UI_AUTH` (`user:password`)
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
