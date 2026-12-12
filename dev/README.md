# Development environment

A Docker Compose stack for trying out and reviewing EventLetter. It runs:

| Service    | Image                     | Reachable at                     |
|------------|---------------------------|----------------------------------|
| `app`      | built from `ops/Dockerfile` | `http://<DEV_HOST>:4000/`       |
| `mailpit`  | `axllent/mailpit:v1.34.1` | `http://<DEV_HOST>:8025/` (web UI) |
| `postgres` | `postgres:17-alpine`      | internal network only            |

Mailpit catches every email the app sends. Nothing leaves the machine.
SMTP (port 1025) is only reachable from inside the stack.

This setup is for development and review. It is not a production deployment.

## Requirements

- Docker Engine with the Compose plugin (v2 or newer)
- About 3 GB free disk space for the build

## First start

```sh
cp dev/.env.example dev/.env
chmod 600 dev/.env
# edit dev/.env: set BIND_IP, DEV_HOST and generate the secrets
docker compose -f dev/compose.dev.yaml --env-file dev/.env up -d --build
```

The first build takes several minutes. On start, the app runs the database
migrations and creates the admin user `admin@example.org` with the password
from `KEILA_PASSWORD`. Registration of new accounts is disabled.

`BIND_IP` decides who can reach the published ports. Use `127.0.0.1` for a
machine-local setup, or the IPv4 address of a private network interface (for
example a VPN such as Tailscale) to share the instance with reviewers on that
network. Do not bind to a public address.

`DEV_HOST` must be the host name you open in the browser; the app uses it for
links in emails and for redirects.

## Sending a test email

1. Log in at `http://<DEV_HOST>:4000/` as `admin@example.org`.
2. Create a project.
3. Under **Senders**, add an SMTP sender:
   host `mailpit`, port `1025`, no TLS, no authentication,
   from address `noreply@example.org`.
4. Add a few contacts. Use invented names and `@example.org` addresses only.
   Never import real contact data into this environment.
5. Create a campaign with that sender and send it.
6. Open `http://<DEV_HOST>:8025/` to see the delivered messages.

## Everyday commands

All commands run from the repository root.

```sh
# Rebuild and restart after code changes
docker compose -f dev/compose.dev.yaml --env-file dev/.env up -d --build app

# Status and logs
docker compose -f dev/compose.dev.yaml --env-file dev/.env ps
docker compose -f dev/compose.dev.yaml --env-file dev/.env logs -f app

# Stop (keeps data)
docker compose -f dev/compose.dev.yaml --env-file dev/.env down

# Stop and delete all data of this stack (database, uploads)
docker compose -f dev/compose.dev.yaml --env-file dev/.env down -v
```

The admin user is only created on an empty database. To change the admin
password later, change it in the app, or reset the stack with `down -v`.

## Screenshots of the documentation

```sh
dev/screenshots.sh
```

builds the image, starts a throwaway installation with demo data, takes all
pictures in `docs/images` with Playwright (desktop 1180 px, phone 375 px) and
removes the installation again. Run it after a change of the interface and
look at every picture before you commit it. Requirements: Docker, Node.js with
the `playwright` package and its Chromium (`npm install -g playwright`,
`npx playwright install chromium`), and optionally `pngquant`. The data comes
from the demo data (`Keila.Demo.Seed`) and `dev/screenshots_data.exs`.

## Running the test suite

The tests need PostgreSQL and the Elixir tool chain. See
[docs/development.md](../docs/development.md) for a local setup, or run them in
the same container image the CI uses (`elixir:1.20-otp-29-alpine`) together with
a `postgres:14-alpine` service, as in `.github/workflows/ci.yml`.
