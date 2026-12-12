#!/usr/bin/env bash
# Takes the screenshots of the documentation (docs/images) from a throwaway
# installation with demo data. Run from anywhere:
#
#   dev/screenshots.sh
#
# Needs Docker, Node.js with the "playwright" package and its Chromium, and
# optionally pngquant to shrink the files. Environment variables:
#
#   IMAGE       image to use instead of building one from ops/Dockerfile
#   SHOTS_PORT  local port of the throwaway installation (default 4811)
#
# Nothing is kept: the containers and the database are removed at the end.
set -euo pipefail

cd "$(dirname "$0")/.."

port="${SHOTS_PORT:-4811}"
name="eventletter-shots-$$"
image="${IMAGE:-}"

cleanup() {
  docker rm -f "${name}-app" "${name}-db" >/dev/null 2>&1 || true
  docker network rm "${name}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

if [ -z "${image}" ]; then
  image="eventletter-screenshots:local"
  docker build -q -f ops/Dockerfile -t "${image}" . >/dev/null
fi

docker network create "${name}" >/dev/null
docker run -d --name "${name}-db" --network "${name}" \
  -e POSTGRES_PASSWORD=screenshots -e POSTGRES_DB=eventletter \
  postgres:17-alpine >/dev/null
until docker exec "${name}-db" pg_isready -q -h 127.0.0.1 -U postgres -d eventletter; do sleep 1; done

secret="$(head -c 96 /dev/urandom | base64 | tr -d '/+=\n')"
password="$(head -c 18 /dev/urandom | base64 | tr -d '/+=\n')"
settings=(
  --network "${name}"
  -e "DB_URL=postgres://postgres:screenshots@${name}-db/eventletter"
  -e "SECRET_KEY_BASE=${secret}"
  -e "HASHID_SALT=screenshots"
  -e URL_HOST=127.0.0.1 -e URL_SCHEMA=http -e "URL_PORT=${port}" -e PORT=4000
  -e DISABLE_REGISTRATION=true -e DISABLE_UPDATE_CHECK=true
  -e MAILER_SMTP_HOST=smtp.example.invalid -e MAILER_SMTP_FROM_EMAIL=noreply@example.org
  -e MAILER_SMTP_AUTH_METHOD=none
  -e KEILA_USER=admin@example.org -e "KEILA_PASSWORD=${password}"
)

if ! log="$(docker run --rm "${settings[@]}" "${image}" eval "Keila.Demo.Seed.run_release()" 2>&1)"; then
  printf '%s\n' "${log}" >&2
  exit 1
fi

log="$(docker run --rm "${settings[@]}" -v "${PWD}/dev/screenshots_data.exs:/shots/data.exs:ro" \
  "${image}" eval '{:ok, _} = Application.ensure_all_started(:keila); Code.eval_file("/shots/data.exs")' 2>&1)" || true
ids="$(printf '%s\n' "${log}" | sed -n 's/^SCREENSHOT_IDS //p')"
if [ -z "${ids}" ]; then
  printf '%s\n' "${log}" >&2
  echo "The data for the screenshots could not be created." >&2
  exit 1
fi

docker run -d --name "${name}-app" "${settings[@]}" -p "127.0.0.1:${port}:4000" "${image}" >/dev/null
ready=
for _ in $(seq 60); do
  if curl -fs -o /dev/null "http://127.0.0.1:${port}/auth/login"; then
    ready=1
    break
  fi
  sleep 2
done
if [ -z "${ready}" ]; then
  docker logs --tail 40 "${name}-app" >&2
  echo "The installation did not answer on port ${port}." >&2
  exit 1
fi

NODE_PATH="${NODE_PATH:-$(npm root -g)}" \
  BASE_URL="http://127.0.0.1:${port}" SCREENSHOT_IDS="${ids}" node dev/screenshots.js

if command -v pngquant >/dev/null; then
  pngquant --force --skip-if-larger --strip --ext .png -- docs/images/*.png || true
fi
ops/check-image-metadata.sh
