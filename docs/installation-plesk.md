# Installation on a server with Plesk

This guide installs EventLetter on a Linux server that Plesk manages.
EventLetter runs in Docker containers. Plesk provides the domain, the
certificate and the web server in front of it. Read the
[general installation guide](installation.md) first; this page replaces its
steps 1 and 4 for Plesk and adds what is specific to Plesk.

It was written for Plesk Obsidian 18.0 on Ubuntu 24.04. Menu names differ a
little between Plesk versions.

All names in this guide are examples. Replace `events.example.org` with your
domain, `example.org` with your main domain and the paths with your own.

## How the parts fit together

```text
Browser ──HTTPS──▶ nginx (Plesk, certificate) ──HTTP──▶ 127.0.0.1:4000 ──▶ EventLetter container ──▶ PostgreSQL container
```

- Plesk's nginx terminates TLS and forwards every request to port 4000 on the
  server itself. The container publishes that port on `127.0.0.1` only, so it is
  not reachable from the internet and needs no firewall rule.
- EventLetter and PostgreSQL run from one Compose file in a directory of your
  choice. Plesk does not manage them. Do not recreate them with the Docker
  extension of Plesk.
- Plesk is responsible for the domain, the certificate and the proxy rule.
  Compose is responsible for everything inside the containers.

## Requirements

- Root access over SSH. The Plesk panel alone is not enough, because the
  containers are started from the command line.
- Docker Engine and the Compose plugin. Check with:

  ```sh
  docker --version
  docker compose version
  ```

  If Docker is missing, install it from the
  [Docker documentation](https://docs.docker.com/engine/install/) for your
  distribution, or add the Docker extension of Plesk, which installs the same
  engine. Compose v2 (`docker compose`, not `docker-compose`) is required.
- A subdomain such as `events.example.org`.
- An SMTP service for the system emails (sign-in notices, password reset), and
  a sender for your campaigns. See [step 7](#7-email).
- At least 1 GB of free RAM and 5 GB of disk space.

## 1. Create the subdomain in Plesk

1. Go to **Websites & Domains → Add Subdomain** (or **Add Domain**, if the
   name has no parent domain on this server).
2. Name it `events` under `example.org`. Let Plesk create the document root;
   it stays empty.
3. Open the new site under **Hosting & DNS → Hosting Settings** and turn PHP
   support off. EventLetter needs no PHP, no database from Plesk and no mailbox.
4. If Plesk manages the DNS of the domain, it creates the `A` record for the
   subdomain. If your DNS is elsewhere, add `A` (and `AAAA`) records that point
   to the server.

If Plesk manages DNS and mail for the subdomain, it may also create MX, SPF
and DMARC records for it. Remove them or turn the mail service off for the
subdomain when you send through an external service; otherwise they contradict
the records of that service.

## 2. Get a certificate

1. Open **SSL/TLS Certificates** of the subdomain and issue a Let's Encrypt
   certificate. Tick the option to secure the domain itself.
2. Under **Hosting & DNS → Hosting Settings**, turn on **Permanent SEO-safe 301
   redirect from HTTP to HTTPS**.

Let's Encrypt validates through port 80. If the domain is behind Cloudflare or
another proxy, set its TLS mode to "Full (strict)" afterwards, or the proxy
and the server redirect to each other in a loop.

## 3. Get the files and start the containers

Pick a directory that belongs to this installation, outside of the document
root of the website, for example `/opt/eventletter`:

```sh
mkdir -p /opt/eventletter && cd /opt/eventletter
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/compose.yaml
curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/.env.example -o .env
chmod 600 .env
```

Edit `.env` as described in [Installation, step 2](installation.md#2-configure):
the version, `URL_HOST=events.example.org`, a new `SECRET_KEY_BASE`, a new
`POSTGRES_PASSWORD`, the address of the first administrator and the SMTP
settings. Leave `HOST_PORT` at `4000` unless another service on the server
already uses that port; in that case choose a free port and use the same port in
step 4.

Then set `TRUSTED_PROXIES` for the proxy. EventLetter counts wrong passwords per
email address and, for requests that come from a trusted proxy, also per IP
address. The proxy reaches the container through the gateway address of the
Docker network, and the app sees that address as the sender. Find it after the
first start:

```sh
docker compose up -d
docker network inspect eventletter_internal \
  --format '{{ (index .IPAM.Config 0).Gateway }}'
```

The command prints an address such as `172.19.0.1`. Put it into `.env`:

```sh
TRUSTED_PROXIES=127.0.0.1,::1,172.19.0.1
```

and apply it:

```sh
docker compose up -d
```

The address can differ on every server and changes if the Compose network is
deleted and created again. Without this setting the application still works,
but the brake for wrong passwords counts per email address only
([Configuration](configuration.md#sign-in-and-sessions)).

Check that the application answers on the server itself:

```sh
docker compose ps
curl -I http://127.0.0.1:4000
```

The first start prints a generated administrator password in the log if you
left `KEILA_PASSWORD` empty (`docker compose logs eventletter`).

## 4. Forward the domain to the container

Plesk already defines `location /` for the site, so a second `location /`
conflicts with it. A regular-expression location takes precedence over the
prefix location and avoids the conflict.

1. Open **Hosting & DNS → Apache & nginx Settings** of the subdomain.
2. Scroll to **Additional nginx directives**. Some versions have one field for
   HTTP and one for HTTPS; use the HTTPS field.
3. Enter:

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

       # EventLetter does not mark its session cookie as Secure itself.
       proxy_cookie_flags ~ secure;

       # Tell browsers to use HTTPS for one year. Turn this on only after the
       # certificate works, because browsers remember it.
       add_header Strict-Transport-Security "max-age=31536000" always;
   }
   ```

4. Click **OK** or **Apply**. Plesk checks the syntax and reloads nginx.

What the lines do:

| Line | Reason |
|---|---|
| `Upgrade` and `Connection` headers | The editor uses WebSockets. Without them it reconnects over and over |
| `client_max_body_size 20m` | PDF attachments and logos up to 20 MB. nginx answers larger uploads with 413 |
| `proxy_read_timeout 300s` | Long requests, for example the import of many contacts |
| `X-Forwarded-For`, `X-Forwarded-Proto` | The application learns the client address and that the request came over HTTPS |
| `proxy_cookie_flags ~ secure` | Adds the `Secure` flag to every cookie, so the browser never sends the session cookie over plain HTTP. Needs nginx 1.19.3 or newer; current Plesk versions ship a newer one |
| `Strict-Transport-Security` | HSTS. Add `includeSubDomains` only if every subdomain of `example.org` is served over HTTPS |

Two points about Plesk:

- Do not add a rule of the Docker extension (**Docker → Proxy rules**) for the
  same site. It writes its own `location /` and competes with this one.
- Plesk's own `location ^~ /.well-known/acme-challenge/` stays in place, so the
  certificate renews without changes.

If a Cloudflare proxy sits in front of the domain, nginx sees Cloudflare's
address as the client. To restore the visitor address, add `set_real_ip_from`
for each address range that Cloudflare publishes and `real_ip_header
CF-Connecting-IP;` in the same field, outside the `location` block.

## 5. First login

Open `https://events.example.org` and sign in with the administrator account
from `.env`. Create a project and a sender, and send a test email to
yourself before you import contacts. The steps after that are in
[Installation, step 5](installation.md#5-first-login).

### Check the result from outside

```sh
curl -sI http://events.example.org | grep -i -E '^(HTTP|location)'
curl -sI https://events.example.org/auth/login | grep -i -E '^(HTTP|strict-transport|set-cookie)'
```

- The first command shows `301` and a `Location` line with the HTTPS address.
- The second shows `200`, the `Strict-Transport-Security` header and, if the
  page sets a cookie, a `Set-Cookie` header that contains `secure`.

If the sign-in page works but the editor does not react, the WebSocket headers
are missing. See [Troubleshooting](troubleshooting.md#the-site-is-not-reachable).

## 6. Backup

Back up the database, the uploads volume and the `.env` file. The commands are
in [Backup and restore](backup.md).

Plesk's own backup does not include Docker volumes. Plesk backs up the
websites, databases and mail that it manages, and the files below
`/var/www/vhosts/`. To get the EventLetter data into the Plesk backup, copy the
dumps into the `private` directory of the subscription, which lies outside of
the document root.

That directory belongs to the system user of the subscription (the user
under which the website runs; see **Hosting & DNS → Hosting Settings** or run
`stat -c %U /var/www/vhosts/example.org/private`). A script that runs as root
must not write into it directly: if the website is ever compromised, that user
can replace a directory there with a symbolic link, and root would then follow
the link and write or change permissions elsewhere. The script below therefore
writes into a directory that only root can use and copies the files **as the
subscription user**.

```bash
#!/bin/bash
# /opt/eventletter/backup.sh, mode 700, owner root, run as root
set -euo pipefail
umask 077

compose_dir=/opt/eventletter
local_dir=/var/backups/eventletter
sub_user=example_user                 # system user of the subscription
private=/var/www/vhosts/example.org/private
target=$private/eventletter-backup
day=$(date +%F)

cd "$compose_dir"
install -d -o root -g root -m 700 "$local_dir"

# 1. Dump and archive into the directory that only root can write.
# Written under another name first, so that a failed run keeps the earlier file.
docker compose exec -T db pg_dump -U eventletter -Fc eventletter \
  > "$local_dir/.database.part"
mv "$local_dir/.database.part" "$local_dir/eventletter-$day.dump"

# tar exits with 1 when a file changes while it is read. That is not an
# error here, so exit codes 0 and 1 pass and everything above 1 stops the script.
rc=0
docker compose run --rm -T -v "$local_dir":/backup --entrypoint tar eventletter \
  --warning=no-file-changed -czf /backup/.uploads.part -C /data uploads || rc=$?
[ "$rc" -le 1 ] || exit "$rc"
mv "$local_dir/.uploads.part" "$local_dir/uploads-$day.tar.gz"

# 2. Copy into the subscription as the subscription user, never as root.
[ ! -L "$private" ] || { echo "$private is a symbolic link" >&2; exit 1; }
runuser -u "$sub_user" -- install -d -m 700 "$target"
[ -d "$target" ] && [ ! -L "$target" ] || { echo "$target is not a plain directory" >&2; exit 1; }
for f in "eventletter-$day.dump" "uploads-$day.tar.gz"; do
  runuser -u "$sub_user" -- sh -c 'umask 077; cat > "$1/$2"' sh "$target" "$f" \
    < "$local_dir/$f"
done

# 3. Keep seven days in both places.
find "$local_dir" -maxdepth 1 -type f -mtime +7 -delete
runuser -u "$sub_user" -- find "$target" -maxdepth 1 -type f -mtime +7 -delete
```

Replace `example_user`, `example.org` and the paths. Make the script readable
for root only (`chmod 700 /opt/eventletter/backup.sh`), and run it once by hand
to see that both directories contain the two files.

Run it every night with **Tools & Settings → Scheduled Tasks → Add Task**,
type "Run a command", system user `root`, a time before the Plesk backup starts:

```sh
/opt/eventletter/backup.sh >> /var/log/eventletter-backup.log 2>&1
```

The log shows a failed night. Check **Tools & Settings → Backup Manager** for the
time of the Plesk backup and that it includes the subscription.

The files in `private/` are readable for the subscription user. Whoever takes
over that website can read the dumps, which contain personal data. If you do not
accept that, skip step 2 of the script and copy `/var/backups/eventletter` off
the server by other means. Store every copy encrypted and keep `.env` in a
password manager as well.

Restore the data on a test instance at least once before you rely on it.

## 7. Email

EventLetter sends two kinds of email:

- System emails (sign-in notices, password reset, notices about two-factor
  sign-in) use the `MAILER_SMTP_*` variables in `.env`.
- Campaigns, event invitations and polls use the senders that you create in the
  web interface per project.

For both you can use an SMTP service or a mailbox on your own mail server.
Notes for a Plesk server:

- Many hosting providers block outgoing port 25. Use port 587 with STARTTLS or
  port 465 with `MAILER_SMTP_TLS_MODE=tls`.
- To send through the Plesk mail server of the same machine, use its host
  name (for example `mail.example.org`) and a mailbox with its password, not
  `localhost`. Inside a container `localhost` is the container itself.
- The sender address must be one that the SMTP server allows for the account.
  If the mailbox is `club@example.org`, that is the address to use. The
  [sender domain](configuration.md#sender-domain) page explains SPF, DKIM and
  DMARC.
- A message sent to a large list through the mailbox of a hosting plan can
  reach the hourly limit of that mail server. Set the sending limit of the
  sender in EventLetter below the limit of the server.

## Upgrading

Plesk updates do not change the containers. Upgrade EventLetter as described in
[Upgrading](upgrading.md): take a backup, change `EVENTLETTER_VERSION` in `.env`,
then run `docker compose pull` and `docker compose up -d`. The proxy rule in
Plesk stays as it is.

Containers start again after a reboot of the server, because the Compose file
sets `restart: unless-stopped` and the Docker service starts with the system.

## Problems that are specific to Plesk

| Symptom | Cause and fix |
|---|---|
| Plesk refuses the directives with a message about a duplicate `location` | Another rule defines the same location, for example one of the Docker extension. Remove that rule for the site |
| 502 Bad Gateway | The container is not running or `HOST_PORT` differs from the port in `proxy_pass`. Check `docker compose ps` and `curl -I http://127.0.0.1:4000` |
| 413 when attaching a PDF | The `client_max_body_size` line is missing in the field of this subdomain, or a lower limit is set in the nginx settings of Plesk |
| Redirect loop | The domain is behind Cloudflare with TLS mode "Flexible". Set "Full (strict)" |
| The certificate cannot be renewed | Port 80 is blocked by the firewall or by a redirect that Plesk does not control. Let's Encrypt needs `/.well-known/acme-challenge/` over HTTP |
| Links in emails start with `http://` or `localhost` | `URL_HOST` is wrong or empty. Keep `URL_SCHEMA=https` and `URL_PORT=443` from the Compose file |
| Wrong passwords are not counted per IP address | `TRUSTED_PROXIES` does not contain the Docker gateway. Repeat the check in step 3 |

More: [Troubleshooting](troubleshooting.md).
