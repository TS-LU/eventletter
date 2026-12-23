#!/usr/bin/env bash
# Installs EventLetter with Docker Compose on a fresh Debian 13 or Ubuntu
# (24.04 or newer) system.
# eventletter.sh runs it inside the new Proxmox container; it works the same
# way in a virtual machine:
#
#   EVENTLETTER_ADMIN_EMAIL=admin@example.org bash install.sh
#
# Settings: docs/installation-proxmox.md
set -euo pipefail

# The shell of the Proxmox host passes on its locale, which the new system lacks.
export LC_ALL=C.UTF-8
umask 022

DIR="${EVENTLETTER_DIR:-/opt/eventletter}"
REPOSITORY="TS-LU/eventletter"

die() {
  echo "Error: $*" >&2
  exit 1
}

[ "$(id -u)" = "0" ] || die "run this script as root"

# Answers of eventletter.sh. The file holds a password: it is read once and
# removed, also when reading it fails.
if [ -n "${1:-}" ]; then
  ANSWERS="$1"
  trap 'rm -f "${ANSWERS}"' EXIT
  # shellcheck disable=SC1090
  . "${ANSWERS}"
  rm -f "${ANSWERS}"
fi

ADMIN_EMAIL="${EVENTLETTER_ADMIN_EMAIL:-}"
[[ "${ADMIN_EMAIL}" =~ ^[^@[:space:]]+@[^@[:space:]]+$ ]] || die "set EVENTLETTER_ADMIN_EMAIL"
[ ! -e "${DIR}/.env" ] || die "${DIR}/.env exists already. See docs/upgrading.md for updates."

# line <name> <value>: a line of .env that Compose takes literally. Inside single
# quotes only the quote itself is escaped; backslashes stay as they are.
line() {
  local value="$2"
  value="${value//\'/\\\'}"
  printf "%s='%s'\n" "$1" "${value}"
}

# All values are checked before anything is installed or written.
for name in EVENTLETTER_ADMIN_EMAIL EVENTLETTER_SMTP_HOST EVENTLETTER_SMTP_PORT EVENTLETTER_SMTP_USER \
  EVENTLETTER_SMTP_PASSWORD EVENTLETTER_SMTP_FROM EVENTLETTER_TRUSTED_PROXY; do
  value="${!name:-}"
  [[ "${value}" != *$'\n'* && "${value}" != *\\ && "${value}" != *\\\'* ]] ||
    die "${name} must not contain a line break, end with a backslash or contain \\'"
done
DOMAIN="${EVENTLETTER_DOMAIN:-}"
DOMAIN="${DOMAIN#https://}"
DOMAIN="${DOMAIN%/}"
[[ -z "${DOMAIN}" || "${DOMAIN}" =~ ^[A-Za-z0-9.-]+$ ]] ||
  die "EVENTLETTER_DOMAIN must be a domain name such as events.example.org"
PROXY="${EVENTLETTER_TRUSTED_PROXY:-}"
[[ -z "${PROXY}" || "${PROXY}" =~ ^[0-9A-Fa-f.:/]+$ ]] ||
  die "EVENTLETTER_TRUSTED_PROXY must be an IP address"

echo "Installing Docker ..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
# The Compose plugin and the Docker client are named differently in Ubuntu.
if grep -qx 'ID=ubuntu' "${OS_RELEASE:-/etc/os-release}"; then
  PACKAGES=(docker.io docker-compose-v2)
else
  PACKAGES=(docker.io docker-cli docker-compose)
fi
apt-get install -y -qq ca-certificates curl openssl "${PACKAGES[@]}" >/dev/null
if [ -d /run/systemd/system ]; then
  # A failure shows up in the check below, with a message.
  systemctl enable --now docker >/dev/null 2>&1 || true
fi
docker info >/dev/null 2>&1 || die "Docker does not run. In an LXC container enable the features nesting and keyctl."
# compose.override.yaml uses "!override", which needs Compose 2.24.4 or newer.
COMPOSE="$(docker compose version --short)"
COMPOSE="${COMPOSE#v}"
[ "$(printf '2.24.4\n%s\n' "${COMPOSE}" | sort -V | head -n 1)" = "2.24.4" ] ||
  die "Docker Compose ${COMPOSE} is too old, 2.24.4 or newer is needed"

VERSION="${EVENTLETTER_VERSION:-}"
if [ -z "${VERSION}" ]; then
  VERSION="$(curl -fsSL "https://api.github.com/repos/${REPOSITORY}/releases/latest" |
    sed -n 's/.*"tag_name": *"v\([0-9][0-9.]*\)".*/\1/p' | head -n 1)" || true
fi
[[ "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  die "could not find the latest release, set EVENTLETTER_VERSION"

if [ -n "${DOMAIN}" ]; then
  URL_HOST="${DOMAIN}"
  URL_SCHEMA=https
  URL_PORT=443
  ADDRESS="https://${URL_HOST}"
else
  URL_HOST=""
  for address in $(hostname -I); do
    [[ "${address}" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || continue
    URL_HOST="${address}"
    break
  done
  [ -n "${URL_HOST}" ] || die "no IPv4 address found"
  URL_SCHEMA=http
  URL_PORT=4000
  ADDRESS="http://${URL_HOST}:4000"
fi

PASSWORD="$(openssl rand -hex 12)"

mkdir -p "${DIR}/backup-status" "${DIR}/backup-download" "${DIR}/terms"
cd "${DIR}"
curl -fsSL "https://raw.githubusercontent.com/${REPOSITORY}/v${VERSION}/deploy/compose.yaml" -o compose.yaml ||
  die "could not download compose.yaml of release ${VERSION}"

# Compose reads this file together with compose.yaml. It opens the port to the
# network and takes the public address from .env, so compose.yaml stays as
# released and an update can replace it.
cat >compose.override.yaml <<'OVERRIDE'
services:
  eventletter:
    ports: !override
      - "${HOST_PORT:-4000}:4000"
    environment:
      URL_SCHEMA: "${PUBLIC_URL_SCHEMA:-https}"
      URL_PORT: "${PUBLIC_URL_PORT:-443}"
OVERRIDE

(
  umask 077
  {
    line EVENTLETTER_VERSION "${VERSION}"
    line URL_HOST "${URL_HOST}"
    line PUBLIC_URL_SCHEMA "${URL_SCHEMA}"
    line PUBLIC_URL_PORT "${URL_PORT}"
    line SECRET_KEY_BASE "$(openssl rand -base64 64 | tr -d '\n')"
    line POSTGRES_PASSWORD "$(openssl rand -hex 24)"
    line KEILA_USER "${ADMIN_EMAIL}"
    line KEILA_PASSWORD "${PASSWORD}"
    # Without an SMTP server the application starts, but sends no system email.
    line MAILER_SMTP_FROM_EMAIL "${EVENTLETTER_SMTP_FROM:-noreply@eventletter.invalid}"
    line MAILER_SMTP_HOST "${EVENTLETTER_SMTP_HOST:-smtp.invalid}"
    line MAILER_SMTP_PORT "${EVENTLETTER_SMTP_PORT:-587}"
    line MAILER_SMTP_USER "${EVENTLETTER_SMTP_USER:-}"
    line MAILER_SMTP_PASSWORD "${EVENTLETTER_SMTP_PASSWORD:-}"
    # Only then wrong passwords are counted per visitor behind a reverse proxy.
    [ -z "${PROXY}" ] || line TRUSTED_PROXIES "127.0.0.1,::1,${PROXY}"
  } >.env.new
  mv .env.new .env
)

echo "Starting EventLetter ${VERSION} ..."
docker compose up -d --quiet-pull --wait --wait-timeout 600 || die "EventLetter did not start.
Look at:        cd ${DIR} && docker compose logs eventletter
Start again:    cd ${DIR} && docker compose up -d
The initial password is KEILA_PASSWORD in ${DIR}/.env; empty that line after
the first successful start."

# The administrator exists now; the password is shown before anything else can
# fail and then leaves the configuration.
cat <<DONE

EventLetter ${VERSION} is running.

  Address:  ${ADDRESS}
  Sign in:  ${ADMIN_EMAIL}
  Password: ${PASSWORD}

The password is shown only now. Change it after the first sign-in.
Settings are in ${DIR}/.env.
DONE
if [ -n "${DOMAIN}" ]; then
  echo "Point your reverse proxy for ${URL_HOST} to port 4000 of this system (with WebSockets)."
fi

sed -i "s/^KEILA_PASSWORD=.*/KEILA_PASSWORD=''/" .env
docker compose up -d --wait --wait-timeout 600 >/dev/null 2>&1 ||
  echo "Warning: the restart without the initial password failed. Run: cd ${DIR} && docker compose up -d" >&2
