#!/usr/bin/env bash
# Tests eventletter.sh with stand-ins for the Proxmox tools; no Proxmox needed.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
mkdir "${WORK}/bin" "${WORK}/pushed"
FAIL=0

stub() {
  cat >"${WORK}/bin/$1"
  chmod +x "${WORK}/bin/$1"
}
stub id <<'STUB'
#!/bin/sh
echo 0
STUB
stub pvesh <<'STUB'
#!/bin/sh
echo 107
STUB
stub pvesm <<'STUB'
#!/bin/sh
printf 'Name Type Status\noff dir inactive\nlocal-lvm lvmthin active\n'
STUB
stub pveam <<'STUB'
#!/bin/sh
case "$1" in
  available) printf 'system debian-13-standard_13.1-1_amd64.tar.zst\nsystem debian-13-standard_13.2-1_amd64.tar.zst\nsystem debian-13-standard_13.2-1_arm64.tar.zst\n' ;;
  download) echo "pveam $*" >>"$LOG" ;;
esac
STUB
stub dpkg <<'STUB'
#!/bin/sh
echo amd64
STUB
stub pct <<'STUB'
#!/bin/sh
echo "pct $*" >>"$LOG"
case "$1" in
  status) grep -q "^pct create $2 " "$LOG" ;;
  push) cp "$3" "$PUSHED/$(basename "$4")" ;;
  exec) case "$*" in *install.sh*) exit "${INSTALL_EXIT:-0}" ;; esac ;;
esac
STUB

run() {
  : >"${WORK}/log"
  env "$@" PATH="${WORK}/bin:${PATH}" LOG="${WORK}/log" PUSHED="${WORK}/pushed" \
    EVENTLETTER_SOURCE_URL="file://${HERE}" \
    bash "${HERE}/eventletter.sh" </dev/null >"${WORK}/out" 2>&1
}

check() {
  local what="$1"
  shift
  if "$@"; then
    echo "ok: ${what}"
  else
    echo "FAILED: ${what}" >&2
    cat "${WORK}/out" "${WORK}/log" >&2
    FAIL=1
  fi
}

# A password with characters that a shell would interpret.
# shellcheck disable=SC2016
SECRET='p a$s'\''w"d'
run EVENTLETTER_ADMIN_EMAIL=admin@example.org EVENTLETTER_SMTP_HOST=smtp.example.org \
  EVENTLETTER_SMTP_PASSWORD="${SECRET}" EVENTLETTER_SMTP_FROM=noreply@example.org
check "installation succeeds" test $? -eq 0
check "newest Debian 13 template of the host's architecture is downloaded" \
  grep -q 'pveam download local-lvm debian-13-standard_13.2-1_amd64' "${WORK}/log"
check "container is unprivileged and can run Docker" \
  grep -q 'pct create 107 .*--unprivileged 1 --features nesting=1,keyctl=1' "${WORK}/log"
# shellcheck disable=SC1091
check "password reaches the container unchanged" \
  test "$(. "${WORK}/pushed/eventletter-answers" && echo "${EVENTLETTER_SMTP_PASSWORD}")" = "${SECRET}"
check "password is not on a command line" bash -c '! grep -qF "p a" "$1"' _ "${WORK}/log"

run EVENTLETTER_ADMIN_EMAIL=
check "a missing email address stops before anything is created" \
  bash -c '[ "$1" -ne 0 ] && ! grep -q "pct create" "$2"' _ $? "${WORK}/log"

run EVENTLETTER_ADMIN_EMAIL=admin@example.org INSTALL_EXIT=1
check "a failed installation is reported with the way to remove the container" \
  bash -c '[ "$1" -ne 0 ] && grep -q "pct destroy 107" "$2"' _ $? "${WORK}/out"

check "the answers are removed from a failed container" \
  grep -q 'pct exec 107 -- rm -f /root/eventletter-answers' "${WORK}/log"

# install.sh with stand-ins for the package manager, Docker and the network.
mkdir "${WORK}/installer"
# The machine that runs the test may have systemd.
stub systemctl <<'STUB'
#!/bin/sh
exit 0
STUB
stub apt-get <<'STUB'
#!/bin/sh
echo "apt-get $*" >>"$LOG"
STUB
stub docker <<'STUB'
#!/bin/sh
case "$*" in
  "compose version --short") echo 2.26.1 ;;
  *--quiet-pull*) exit "${FIRST_EXIT:-0}" ;;
  "compose up"*) exit "${SECOND_EXIT:-0}" ;;
esac
STUB
stub curl <<'STUB'
#!/bin/sh
while [ $# -gt 0 ]; do
  [ "$1" != "-o" ] || { echo "services: {}" >"$2"; exit 0; }
  shift
done
echo '{"tag_name": "v1.2.3"}'
STUB
stub hostname <<'STUB'
#!/bin/sh
echo "fd00::1 192.0.2.7 "
STUB

install() {
  rm -rf "${WORK}/installer/app"
  : >"${WORK}/log"
  env EVENTLETTER_ADMIN_EMAIL=admin@example.org "$@" PATH="${WORK}/bin:${PATH}" \
    LOG="${WORK}/log" EVENTLETTER_DIR="${WORK}/installer/app" \
    bash "${HERE}/install.sh" >"${WORK}/out" 2>&1
}
ENV_FILE="${WORK}/installer/app/.env"

# shellcheck disable=SC1003
BACKSLASH='a\b'\''c'
install EVENTLETTER_SMTP_PASSWORD="${BACKSLASH}"
check "the installer succeeds" test $? -eq 0
check "it installs the latest release" grep -q "^EVENTLETTER_VERSION='1.2.3'" "${ENV_FILE}"
check "it takes the IPv4 address" grep -q "^URL_HOST='192.0.2.7'" "${ENV_FILE}"
check "backslashes stay single and quotes are escaped" \
  grep -qF "MAILER_SMTP_PASSWORD='a\\b\\'c'" "${ENV_FILE}"
check "the initial password leaves .env" grep -qx "KEILA_PASSWORD=''" "${ENV_FILE}"
check "and is shown" grep -qE 'Password: [0-9a-f]{24}' "${WORK}/out"

install SECOND_EXIT=1
check "a failed restart still shows the password" grep -qE 'Password: [0-9a-f]{24}' "${WORK}/out"

install FIRST_EXIT=1
check "a failed start says where the password is" grep -q 'KEILA_PASSWORD in' "${WORK}/out"

install EVENTLETTER_DOMAIN=https://events.example.org/ EVENTLETTER_TRUSTED_PROXY=192.0.2.9
check "a pasted URL becomes the domain" grep -q "^URL_HOST='events.example.org'" "${ENV_FILE}"
check "the reverse proxy is trusted" \
  grep -q "^TRUSTED_PROXIES='127.0.0.1,::1,192.0.2.9'" "${ENV_FILE}"

install EVENTLETTER_ADMIN_EMAIL="a@example.org\\"
check "an address that would break .env is refused" \
  bash -c '[ "$1" -ne 0 ] && ! grep -q apt-get "$2"' _ $? "${WORK}/log"

install EVENTLETTER_DOMAIN='a b'
check "an invalid value stops before anything is installed" \
  bash -c '[ "$1" -ne 0 ] && ! grep -q apt-get "$2"' _ $? "${WORK}/log"

exit "${FAIL}"
