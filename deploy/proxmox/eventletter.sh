#!/usr/bin/env bash
# Creates a Proxmox VE container (LXC) and installs EventLetter in it.
# Run as root in the shell of the Proxmox host:
#
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/proxmox/eventletter.sh)"
#
# Guide and all settings: docs/installation-proxmox.md
set -euo pipefail

SOURCE_URL="${EVENTLETTER_SOURCE_URL:-https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/proxmox}"

die() {
  echo "Error: $*" >&2
  exit 1
}

# ask <variable> <question> [secret]: keeps a value that is already set.
ask() {
  local name="$1" question="$2" secret="${3:-}" answer=""
  [ -z "${!name+x}" ] || return 0
  if [ -t 0 ]; then
    if [ -n "${secret}" ]; then
      read -rsp "${question}: " answer
      echo
    else
      read -rp "${question}: " answer
    fi
  fi
  printf -v "${name}" '%s' "${answer}"
}

cleanup() {
  if pct status "${CTID}" >/dev/null 2>&1; then
    pct exec "${CTID}" -- rm -f /root/eventletter-answers >/dev/null 2>&1 || true
    echo >&2
    echo "The installation did not finish. Container ${CTID} still exists for inspection." >&2
    echo "Remove it with: pct stop ${CTID}; pct destroy ${CTID}" >&2
  fi
  rm -rf "${WORK}"
}

# first_storage <content type>: the first active storage that accepts it.
first_storage() {
  pvesm status --content "$1" | awk 'NR > 1 && $3 == "active" { print $1; exit }'
}

# The script runs from main() at the end, so that a download that breaks off
# runs nothing.
main() {
# A stricter umask of the shell would make the new container unreadable for itself.
umask 022
[ "$(id -u)" = "0" ] || die "run this script as root on the Proxmox host"
for command in pct pveam pvesm pvesh curl dpkg; do
  command -v "${command}" >/dev/null || die "'${command}' not found. Is this a Proxmox VE host?"
done

ask EVENTLETTER_ADMIN_EMAIL "Email address of the first administrator"
[[ "${EVENTLETTER_ADMIN_EMAIL}" =~ ^[^@[:space:]]+@[^@[:space:]]+$ ]] ||
  die "an email address is needed (EVENTLETTER_ADMIN_EMAIL)"
ask EVENTLETTER_DOMAIN "Domain with HTTPS through your reverse proxy (empty: local network only)"
if [ -n "${EVENTLETTER_DOMAIN}" ]; then
  EVENTLETTER_DOMAIN="${EVENTLETTER_DOMAIN#https://}"
  EVENTLETTER_DOMAIN="${EVENTLETTER_DOMAIN%/}"
  [[ "${EVENTLETTER_DOMAIN}" =~ ^[A-Za-z0-9.-]+$ ]] ||
    die "the domain must be a name such as events.example.org"
  ask EVENTLETTER_TRUSTED_PROXY "IP address of your reverse proxy (empty: unknown)"
fi
ask EVENTLETTER_SMTP_HOST "SMTP server for sign-in and password emails (empty: set up later)"
if [ -n "${EVENTLETTER_SMTP_HOST}" ]; then
  ask EVENTLETTER_SMTP_PORT "SMTP port (empty: 587)"
  ask EVENTLETTER_SMTP_USER "SMTP user name"
  ask EVENTLETTER_SMTP_PASSWORD "SMTP password" secret
  ask EVENTLETTER_SMTP_FROM "Sender address of these emails"
  [ -n "${EVENTLETTER_SMTP_FROM}" ] || die "a sender address is needed with an SMTP server"
fi

CTID="${CTID:-$(pvesh get /cluster/nextid)}"
CT_HOSTNAME="${CT_HOSTNAME:-eventletter}"
CT_CORES="${CT_CORES:-2}"
CT_MEMORY="${CT_MEMORY:-2048}"
CT_DISK="${CT_DISK:-8}"
CT_BRIDGE="${CT_BRIDGE:-vmbr0}"
CT_STORAGE="${CT_STORAGE:-$(first_storage rootdir)}"
CT_TEMPLATE_STORAGE="${CT_TEMPLATE_STORAGE:-$(first_storage vztmpl)}"
[ -n "${CT_STORAGE}" ] || die "no storage for containers found, set CT_STORAGE"
[ -n "${CT_TEMPLATE_STORAGE}" ] || die "no storage for templates found, set CT_TEMPLATE_STORAGE"
! pct status "${CTID}" >/dev/null 2>&1 || die "a container with the ID ${CTID} exists already"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
curl -fsSL "${SOURCE_URL}/install.sh" -o "${WORK}/install.sh" ||
  die "could not download the installer from ${SOURCE_URL}"

# The answers reach the container as a file, not on a command line.
(
  umask 077
  for name in EVENTLETTER_ADMIN_EMAIL EVENTLETTER_DOMAIN EVENTLETTER_VERSION \
    EVENTLETTER_SMTP_HOST EVENTLETTER_SMTP_PORT EVENTLETTER_SMTP_USER \
    EVENTLETTER_SMTP_PASSWORD EVENTLETTER_SMTP_FROM EVENTLETTER_TRUSTED_PROXY; do
    printf '%s=%q\n' "${name}" "${!name-}"
  done >"${WORK}/answers"
)

echo "Looking for the Debian 13 template ..."
pveam update >/dev/null || echo "Warning: the template list could not be updated" >&2
# The list holds templates for several architectures; take the one of this host.
ARCH="$(dpkg --print-architecture)"
TEMPLATE="$(pveam available --section system |
  awk -v arch="_${ARCH}." '$2 ~ /^debian-13-standard/ && index($2, arch) { print $2 }' |
  sort -V | tail -n 1)"
[ -n "${TEMPLATE}" ] || die "no Debian 13 template available for ${ARCH}"
DOWNLOADED="$(pveam list "${CT_TEMPLATE_STORAGE}")"
if ! grep -qF "${TEMPLATE}" <<<"${DOWNLOADED}"; then
  pveam download "${CT_TEMPLATE_STORAGE}" "${TEMPLATE}"
fi

# The download above can take minutes; the ID must still be free, because the
# clean-up below speaks about the container with this ID.
! pct status "${CTID}" >/dev/null 2>&1 || die "a container with the ID ${CTID} exists already"
trap cleanup EXIT
echo "Creating container ${CTID} (${CT_HOSTNAME}) ..."
# nesting and keyctl let Docker run in an unprivileged container.
pct create "${CTID}" "${CT_TEMPLATE_STORAGE}:vztmpl/${TEMPLATE}" \
  --hostname "${CT_HOSTNAME}" \
  --cores "${CT_CORES}" \
  --memory "${CT_MEMORY}" \
  --swap 512 \
  --rootfs "${CT_STORAGE}:${CT_DISK}" \
  --net0 "name=eth0,bridge=${CT_BRIDGE},ip=dhcp" \
  --unprivileged 1 \
  --features nesting=1,keyctl=1 \
  --onboot 1

pct start "${CTID}"

echo "Waiting for the network of the container ..."
tries=0
until pct exec "${CTID}" -- getent hosts ghcr.io >/dev/null 2>&1; do
  tries=$((tries + 1))
  [ "${tries}" -lt "${NETWORK_TRIES:-60}" ] || die "the container has no network (bridge ${CT_BRIDGE}, DHCP)"
  sleep 1
done

pct push "${CTID}" "${WORK}/install.sh" /root/eventletter-install.sh --perms 700
pct push "${CTID}" "${WORK}/answers" /root/eventletter-answers --perms 600
pct exec "${CTID}" -- bash /root/eventletter-install.sh /root/eventletter-answers

trap 'rm -rf "${WORK}"' EXIT
echo
echo "Container ${CTID} is ready. Open its shell with: pct enter ${CTID}"
}

main "$@"
