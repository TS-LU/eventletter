#!/usr/bin/env bash
# Resets the demo instance: stops the application, makes a new empty database,
# fills it with the invented data of Keila.Demo.Seed, empties the uploads and
# starts the application again (ADR 0021, docs/demo.md).
#
# The folder holds compose.demo.yaml, .env and the folder demo/ (with this
# script and nginx.conf), as in deploy/ of the repository. Run it from cron at
# the hours the banner announces. For the default of three hours, in UTC:
#   0 */3 * * *  /srv/eventletter-demo/demo/reset.sh >> /srv/eventletter-demo/reset.log 2>&1
#
# The data is made new every time, not copied from a prepared database, so
# that the dates (events, polls, sent emails) are always around the day of the
# reset. It takes about half a minute; the demo is not reachable meanwhile.
set -eu -o pipefail

cd "$(dirname "$0")/.."
COMPOSE=(docker compose -f compose.demo.yaml)

echo "$(date -u +%FT%TZ) reset started"

"${COMPOSE[@]}" up -d --wait db
"${COMPOSE[@]}" stop app

psql_db() { "${COMPOSE[@]}" exec -T db psql -v ON_ERROR_STOP=1 -U eventletter -d postgres "$@"; }
psql_db -c 'DROP DATABASE IF EXISTS demo WITH (FORCE)'
psql_db -c 'CREATE DATABASE demo'

"${COMPOSE[@]}" run --rm --no-deps --entrypoint sh app \
  -c 'find /data/uploads -mindepth 1 -delete'

# Migrates, creates the first administrator and the demo data.
"${COMPOSE[@]}" run --rm --no-deps app eval 'Keila.Demo.Seed.run_release()'

"${COMPOSE[@]}" up -d app proxy

echo "$(date -u +%FT%TZ) reset done"
