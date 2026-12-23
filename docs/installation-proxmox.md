# Installation on Proxmox VE

One command creates a container (LXC) on your Proxmox VE host and installs
EventLetter with PostgreSQL in it.

## Install

Open the shell of the Proxmox host as `root` and run:

```sh
bash -c "$(curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/proxmox/eventletter.sh)"
```

You can read [the script](../deploy/proxmox/eventletter.sh) and
[the installer](../deploy/proxmox/install.sh) before you run it. It asks for:

- the email address of the first administrator,
- a domain, if your reverse proxy serves EventLetter with HTTPS (leave it empty
  to use it in your local network), and then the IP address of that proxy, so
  that wrong passwords are counted per visitor,
- an SMTP server for sign-in and password emails (you can set it up later).

At the end it shows the address and the initial password. The password is shown
only once; change it after the first sign-in.

The container is unprivileged, runs Debian 13 and has the features `nesting`
and `keyctl`, which Docker needs. EventLetter is in `/opt/eventletter`.

The installation has been tested on Proxmox VE 9.2 in a local network. The way
with a domain behind a reverse proxy and with an SMTP server has not been tested
on a real host yet.

## Settings

The defaults can be changed with variables in front of the command, for example
`CTID=120 CT_MEMORY=4096 bash -c "$(curl …)"`.

| Variable | Default |
|---|---|
| `CTID` | next free ID |
| `CT_HOSTNAME` | `eventletter` |
| `CT_CORES` | `2` |
| `CT_MEMORY` | `2048` (MB) |
| `CT_DISK` | `8` (GB) |
| `CT_BRIDGE` | `vmbr0` (DHCP) |
| `CT_STORAGE` | first active storage for containers |
| `CT_TEMPLATE_STORAGE` | first active storage for templates |
| `EVENTLETTER_VERSION` | latest release |

The questions have variables too: `EVENTLETTER_ADMIN_EMAIL`,
`EVENTLETTER_DOMAIN`, `EVENTLETTER_TRUSTED_PROXY`, `EVENTLETTER_SMTP_HOST`, `EVENTLETTER_SMTP_PORT`,
`EVENTLETTER_SMTP_USER`, `EVENTLETTER_SMTP_PASSWORD` and
`EVENTLETTER_SMTP_FROM`. A variable that is set is not asked for, also when it
is empty.

## Local network or domain

**Without a domain** EventLetter is at `http://<address of the container>:4000`.
Give the container a fixed address in your router (DHCP reservation): the pages
with live updates work only under the address in `URL_HOST` and the
[further addresses](configuration.md#further-addresses) that you list. This way has no
encryption and no passkeys, and links in emails work only in your network. Use
it for trying out, not for inviting people.

**With a domain** point your reverse proxy to port 4000 of the container, with
TLS and WebSockets; see [Reverse proxy](installation.md#4-reverse-proxy). Port
4000 itself speaks plain HTTP: do not open it to the internet.

To switch to a domain later, set these lines in `/opt/eventletter/.env` and run
`docker compose up -d` in that folder:

```
URL_HOST='events.example.org'
PUBLIC_URL_SCHEMA='https'
PUBLIC_URL_PORT='443'
```

Add `TRUSTED_PROXIES='127.0.0.1,::1,<address of your reverse proxy>'` as well, so
that wrong passwords and public forms are also limited per visitor
([`TRUSTED_PROXIES`](configuration.md)).

## Email

Without an SMTP server EventLetter runs, but sends no sign-in or password
emails. Set the `MAILER_SMTP_*` variables in `/opt/eventletter/.env`, see
[Configuration](configuration.md), and run `docker compose up -d`. Invitations
and newsletters are sent through the senders that you add in a project.

## Backups and updates

Include the container in the backup job of Proxmox VE, or see
[Backup](backup.md).

Before an update take a snapshot of the container and read
[Upgrading](upgrading.md). Then change `EVENTLETTER_VERSION` in
`/opt/eventletter/.env` and run:

```sh
cd /opt/eventletter
docker compose pull
docker compose up -d
```

`compose.override.yaml` holds what differs from the standard installation. Keep
it when you replace `compose.yaml`.

## Ubuntu, Debian or a virtual machine

The installer also works without Proxmox, on a fresh Debian 13 or Ubuntu 24.04
(or newer) system, for example a virtual machine (which Proxmox recommends for
Docker workloads). Run as `root`:

```sh
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/proxmox/install.sh
EVENTLETTER_ADMIN_EMAIL=admin@example.org bash install.sh
```

## If something fails

The script keeps the container, so that you can look into it with
`pct enter <ID>`, and prints how to remove it. If Docker reports that it may
not open `net.ipv4.ip_unprivileged_port_start`, update the Proxmox host. See
also [Troubleshooting](troubleshooting.md).
