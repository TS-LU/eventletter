#!/usr/bin/env bash
# Starts an EventLetter image with a new PostgreSQL database, waits until it is
# ready and exercises the parts that are built with native code.
#
# Usage: ops/smoke-test.sh <image>
set -euo pipefail

image="${1:?usage: smoke-test.sh <image>}"
name="eventletter-smoke-$$"

cleanup() {
  status=$?
  if [ "${status}" -ne 0 ]; then
    docker logs --tail 100 "${name}" >&2 || true
  fi
  docker rm -f -v "${name}" "${name}-db" >/dev/null 2>&1 || true
  docker network rm "${name}" >/dev/null 2>&1 || true
  exit "${status}"
}
trap cleanup EXIT

docker network create "${name}" >/dev/null
docker run -d --name "${name}-db" --network "${name}" --network-alias db \
  -e POSTGRES_PASSWORD=smoke postgres:17-alpine >/dev/null
# Over TCP: the server that initialises a new database only listens on a socket.
for _ in $(seq 60); do
  docker exec "${name}-db" pg_isready -q -h 127.0.0.1 -U postgres && break
  sleep 1
done

# Throwaway values: the database and the application only live for this test.
docker run -d --name "${name}" --network "${name}" \
  -e DB_URL=postgres://postgres:smoke@db/postgres \
  -e SECRET_KEY_BASE="$(printf 'smoke-test-only-%.0s' 1 2 3 4 5)" \
  -e URL_HOST=localhost -e URL_SCHEMA=http -e URL_PORT=4000 \
  -e KEILA_USER=admin@example.org -e KEILA_PASSWORD=smoke-test-password \
  -e USER_CONTENT_DIR=/data/uploads \
  -e DISABLE_UPDATE_CHECK=true \
  -e MAILER_SMTP_HOST=smtp.invalid -e MAILER_SMTP_FROM_EMAIL=noreply@example.org \
  -e MAILER_SMTP_USER= -e MAILER_SMTP_PASSWORD= \
  "${image}" >/dev/null

ready=0
for _ in $(seq 180); do
  if docker exec "${name}" wget -q -O /dev/null http://127.0.0.1:4000/health/ready 2>/dev/null; then
    ready=1
    break
  fi
  [ "$(docker inspect -f '{{.State.Running}}' "${name}")" = "true" ] || break
  sleep 1
done
[ "${ready}" -eq 1 ] || { echo "EventLetter did not become ready" >&2; exit 1; }

docker exec "${name}" wget -q -O /dev/null http://127.0.0.1:4000/auth/login

# Password hashes, newsletters (MJML), Markdown and PDF use native libraries,
# which differ between processor architectures.
checks='
true = Argon2.verify_pass("smoke", Argon2.hash_pwd_salt("smoke"))
{:ok, _html} = Mjml.to_html("<mjml><mj-body><mj-section><mj-column><mj-text>Smoke</mj-text></mj-column></mj-section></mj-body></mjml>")
{:ok, _html} = MDEx.to_html("# Smoke")
{:ok, "%PDF" <> _} = Typst.render_to_pdf("= Smoke", [])
IO.puts("native libraries ok")
'
docker exec -u default "${name}" /opt/app/bin/keila rpc "${checks}" | grep -x "native libraries ok"

echo "Smoke test passed: ${image} ($(docker exec "${name}" uname -m))"
