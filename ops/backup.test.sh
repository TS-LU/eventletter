#!/usr/bin/env bash
# Tests of ops/backup.sh with a stand-in for Docker. Run from anywhere.
set -u -o pipefail

script="$(cd "$(dirname "$0")" && pwd)/backup.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/bin" "$work/data/uploads"
echo first > "$work/data/uploads/kept.txt"
echo second > "$work/data/uploads/removed.txt"

# "docker compose exec -T <service> <command>"
cat > "$work/bin/docker" <<'STUB'
#!/usr/bin/env bash
service="$4"
shift 4
if [ "$service" = db ]; then
  if [ -n "${DUMP_HANGS:-}" ]; then
    printf partial
    sleep 3
  fi
  # A file that is deleted and one that arrives while the database is dumped.
  if [ -n "${CHANGE_UPLOADS:-}" ]; then
    rm "$UPLOADS_PATH/removed.txt"
    echo third > "$UPLOADS_PATH/added.txt"
  fi
  [ -z "${DUMP_FAILS:-}" ] || exit 1
  echo dump
else
  # The commands run on this machine here, so the stand-in only lets them touch
  # the working folder of the test, whatever the script asks for.
  echo "$*" >> "$STUB_ROOT/app-calls"
  for arg in "$@"; do
    case "$arg" in
      *..*) exit 99 ;;
      rm | cp | mkdir | tar | -* | czf | uploads | "$STUB_ROOT"/*) ;;
      *) exit 99 ;;
    esac
  done
  if [ -n "${CLEANUP_FAILS:-}" ] && [ "$1" = rm ] && [ -f "$SNAPSHOT_DIR/uploads/kept.txt" ]; then
    exit 1
  fi
  "$@"
fi
STUB
chmod +x "$work/bin/docker"

# A fixed time, so that two runs get the same name.
cat > "$work/bin/date" <<'STUB'
#!/bin/sh
if [ "$1" = "+%F-%H%M%S" ]; then echo 2026-01-02-030405; else exec /bin/date "$@"; fi
STUB
chmod +x "$work/bin/date"

export STUB_ROOT="$work"
export PATH="$work/bin:$PATH" UPLOADS_PATH="$work/data/uploads" SNAPSHOT_DIR="$work/snapshot"
export BACKUP_DIR="$work/backups" BACKUP_STATUS_FILE="$work/status/status.json"

failures=0
check() {
  # $1 description, the rest is the command that has to succeed
  local name="$1"
  shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name" >&2; failures=$((failures + 1)); fi
}
run() { "$script" > "$work/out" 2>&1; code=$?; }
exits() { [ "$code" -eq "$1" ]; }
status_is() { grep -q "\"status\":\"$1\"" "$BACKUP_STATUS_FILE"; }
sets() { find "$BACKUP_DIR" -maxdepth 1 -name 'database-*.dump' | wc -l; }
has_sets() { [ "$(sets)" -eq "$1" ]; }
no_staging() { [ -z "$(find "$BACKUP_DIR" -maxdepth 1 -name '.staging*')" ]; }
checksums() { (cd "$BACKUP_DIR" && sha256sum database-* uploads-*); }

CHANGE_UPLOADS=1 run
check "a run succeeds" exits 0
check "the status says ok" status_is ok
check "one set of files" has_sets 1
listing="$(tar -tzf "$BACKUP_DIR"/uploads-*.tar.gz)"
for file in kept removed added; do
  check "the archive has the $file file" grep -q "uploads/$file.txt" <<< "$listing"
done
check "the copy in the container is removed" test ! -e "$SNAPSHOT_DIR"
before="$(checksums)"

BACKUP_DIR="$work/bin/date/backups" run
check "an inaccessible backup folder exits with 1" exits 1
check "a previous success is replaced by a failure" status_is failed
check "an inaccessible target leaves the earlier backup intact" test "$before" = "$(checksums)"

DUMP_FAILS=1 run
check "a failed dump exits with 1" exits 1
check "the status says failed" status_is failed
check "the earlier backup is unchanged" test "$before" = "$(checksums)"
check "no staging folder is left" no_staging

run
check "a second run at the same time of day succeeds" exits 0
check "and keeps the first set" has_sets 2

DUMP_HANGS=1 "$script" > "$work/out" 2>&1 &
first=$!
# Until it is in the middle of the dump, at most ten seconds.
for _ in $(seq 100); do
  compgen -G "$BACKUP_DIR/.staging.*/database.dump" > /dev/null && break
  sleep 0.1
done
run
check "a second run beside a running one is refused" exits 75
kill -TERM "$first"
wait "$first"
check "an interrupted run fails" test $? -ne 0
check "an interrupted run writes failed" status_is failed
check "an interrupted run adds no set" has_sets 2
check "an interrupted run leaves no staging folder" no_staging

touch -d '7 days ago 12 hours ago' "$BACKUP_DIR/database-2026-01-02-030405.dump"
touch -d '6 days ago 12 hours ago' "$BACKUP_DIR"/database-2026-01-02-030405-*.dump
run
check "old files are deleted after the full number of days" \
  test ! -e "$BACKUP_DIR/database-2026-01-02-030405.dump"
check "younger files stay" has_sets 2

BACKUP_KEEP_DAYS=soon run
check "an invalid number of days fails" exits 1
check "and says so in the status" status_is failed

for bad_uploads in relative "$work/data/./uploads" "$work/data//uploads"; do
  : > "$work/app-calls"
  UPLOADS_PATH="$bad_uploads" run
  check "an ambiguous uploads path is refused" exits 1
  check "no app command runs with an ambiguous uploads path" test ! -s "$work/app-calls"
done

for bad in relative "$UPLOADS_PATH" "$UPLOADS_PATH/copy" "$work/data" "$work/data/x/../uploads"; do
  : > "$work/app-calls"
  SNAPSHOT_DIR="$bad" run
  check "SNAPSHOT_DIR=${bad#"$work"} is refused" exits 1
  check "and nothing runs in the container" test ! -s "$work/app-calls"
done
check "the uploads are still there" test -f "$UPLOADS_PATH/kept.txt"

sets_before="$(sets)"
archives_before="$(find "$BACKUP_DIR" -maxdepth 1 -name 'uploads-*.tar.gz' | wc -l)"
CLEANUP_FAILS=1 run
check "an upload cleanup failure returns 2" exits 2
check "an upload cleanup failure is visible" status_is failed
check "the backup was created" has_sets "$((sets_before + 1))"
check "the uploads were also stored" test "$(find "$BACKUP_DIR" -maxdepth 1 -name 'uploads-*.tar.gz' | wc -l)" -eq "$((archives_before + 1))"
run
check "the next run works" exits 0
check "the next run removes the snapshot" test ! -e "$SNAPSHOT_DIR"

BACKUP_STATUS_FILE="$work/bin/date/status.json" run
check "a status file that cannot be written exits with 3" exits 3

[ "$failures" -eq 0 ] || { echo "$failures failed" >&2; exit 1; }
