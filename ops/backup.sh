#!/usr/bin/env bash
# Makes a backup of the database and of the uploads and writes a status file
# that the page "Backups" of EventLetter shows (ADR 0020, docs/backup.md).
#
# A run either adds a complete set of two files or nothing. Only one run at a
# time. Exit code: 0 done, 1 no backup was made, 2 the backup was made but
# cleanup failed, 3 the status file could not be written, 75
# another run is in progress. Needs bash, flock and tar on the host.
#
# Run it from cron on the host, in the folder of the compose file, for example:
#   15 3 * * *  cd /srv/eventletter && ./backup.sh
#
# Settings (environment variables, all optional):
#   BACKUP_DIR          Where the files go. Default: ./backups
#   BACKUP_KEEP_DAYS    How many full days to keep, at least 1. Default: 7
#   BACKUP_STATUS_FILE  Path of the status file on the host. Mount its folder
#                       into the container and set the variable there to the
#                       path inside the container. Keep it apart from
#                       BACKUP_DIR, so that the application cannot reach the
#                       backups. Default: ./backup-status/backup-status.json
#   DB_SERVICE          Compose service of the database. Default: db
#   DB_USER             Database user. Default: eventletter
#   DB_NAME             Database name. Default: eventletter
#   APP_SERVICE         Compose service of the application. Default: eventletter
#   UPLOADS_PATH        Uploads folder inside the container. Default: /data/uploads
#   SNAPSHOT_DIR        Folder inside the container for the copy of the uploads
#                       while the backup runs. It is deleted at the start and at
#                       the end, so it has to be an absolute path apart from
#                       UPLOADS_PATH. Default: /tmp/eventletter-backup
set -u -o pipefail

BACKUP_DIR="${BACKUP_DIR:-./backups}"
BACKUP_KEEP_DAYS="${BACKUP_KEEP_DAYS:-7}"
BACKUP_STATUS_FILE="${BACKUP_STATUS_FILE:-./backup-status/backup-status.json}"
DB_SERVICE="${DB_SERVICE:-db}"
DB_USER="${DB_USER:-eventletter}"
DB_NAME="${DB_NAME:-eventletter}"
APP_SERVICE="${APP_SERVICE:-eventletter}"
UPLOADS_PATH="${UPLOADS_PATH:-/data/uploads}"
SNAPSHOT_DIR="${SNAPSHOT_DIR:-/tmp/eventletter-backup}"

umask 077
# The application reads the status folder as another user.
status_dir="$(dirname "$BACKUP_STATUS_FILE")"
if [ ! -d "$status_dir" ]; then
  mkdir -p "$status_dir" && chmod 755 "$status_dir"
fi

# Set once the files of this run are in place.
dump=""
uploads=""
staging=""

size() {
  if [ -n "$1" ]; then stat -c %s "$1" 2>/dev/null || echo 0; else echo 0; fi
}

write_status() {
  # $1 status (ok|failed), $2 message. The file is replaced in one step so
  # that the application never reads half a file.
  local tmp
  tmp="$(mktemp "$BACKUP_STATUS_FILE.XXXXXX")" || return 1
  printf '{"status":"%s","finished_at":"%s","database_bytes":%s,"uploads_bytes":%s,"message":"%s"}\n' \
    "$1" "$(date -u +%FT%TZ)" "$(size "$dump")" "$(size "$uploads")" "$2" > "$tmp" &&
    chmod 644 "$tmp" &&
    mv "$tmp" "$BACKUP_STATUS_FILE" || {
    rm -f "$tmp"
    return 1
  }
}

fail() {
  write_status failed "$1"
  echo "Backup failed: $1" >&2
  exit 1
}

mkdir -p "$BACKUP_DIR" || fail "Creating the backup folder failed"

exec 9> "$BACKUP_DIR/.lock" || fail "Opening the backup lock failed"
if ! flock -n 9; then
  echo "Another backup is running" >&2
  exit 75
fi

in_app() {
  docker compose exec -T "$APP_SERVICE" "$@"
}

snapshot_removed=false
cleanup() {
  if [ -n "$staging" ]; then
    rm -rf "$staging"
    [ "$snapshot_removed" = true ] || in_app rm -rf "$SNAPSHOT_DIR"
  fi
}
trap cleanup EXIT
trap 'fail "The backup was interrupted"' HUP INT TERM

case "$BACKUP_KEEP_DAYS" in
  "" | *[!0-9]* | 0*) fail "BACKUP_KEEP_DAYS has to be a number of days, at least 1" ;;
esac

# The folder for the copy is emptied and deleted. It has to be a plain absolute
# path that neither is, contains nor lies inside the uploads folder.
snapshot="${SNAPSHOT_DIR%/}"
uploads_dir="${UPLOADS_PATH%/}"
case "$uploads_dir/" in
  / | *//* | */./* | */../*) fail "UPLOADS_PATH has to be a plain path below /" ;;
  /*) ;;
  *) fail "UPLOADS_PATH has to be an absolute path" ;;
esac
case "$snapshot/" in
  / | *//* | */./* | */../*) fail "SNAPSHOT_DIR has to be a plain path below /" ;;
  /*) ;;
  *) fail "SNAPSHOT_DIR has to be an absolute path" ;;
esac
case "$snapshot/" in
  "$uploads_dir"/*) fail "SNAPSHOT_DIR must not be inside UPLOADS_PATH" ;;
esac
case "$uploads_dir/" in
  "$snapshot"/*) fail "SNAPSHOT_DIR must not contain UPLOADS_PATH" ;;
esac

# Left over from a run that was killed. No other run is active here.
rm -rf "$BACKUP_DIR"/.staging.*
staging="$(mktemp -d "$BACKUP_DIR/.staging.XXXXXX")" || fail "Creating a working folder failed"
# The uploads are copied before and after the dump, into the same folder. So the
# archive also has a file that the database still names although it was deleted
# during the run, and a file that arrived during the run. The copy stays inside
# the container: nothing that comes from it is ever unpacked on the host.
uploads_name="$(basename "$UPLOADS_PATH")"
copy_uploads() {
  in_app cp -a "$UPLOADS_PATH/." "$SNAPSHOT_DIR/$uploads_name/"
}

in_app rm -rf "$SNAPSHOT_DIR" && in_app mkdir -p "$SNAPSHOT_DIR/$uploads_name" ||
  fail "Creating a working folder in the container failed"
copy_uploads || fail "Copying the uploads failed"

docker compose exec -T "$DB_SERVICE" pg_dump -U "$DB_USER" -Fc "$DB_NAME" > "$staging/database.dump" ||
  fail "Dumping the database failed"
[ -s "$staging/database.dump" ] || fail "The database dump is empty"

copy_uploads || fail "Copying the uploads failed"

in_app tar czf - -C "$SNAPSHOT_DIR" "$uploads_name" > "$staging/uploads.tar.gz" ||
  fail "Packing the uploads failed"
tar tzf "$staging/uploads.tar.gz" > /dev/null || fail "The archive of the uploads is damaged"

# Retention uses mtime. Age both parts from the end of the snapshot.
touch -r "$staging/uploads.tar.gz" "$staging/database.dump" ||
  fail "Setting the backup time failed"

stamp="$(date +%F-%H%M%S)"
if [ -e "$BACKUP_DIR/database-$stamp.dump" ] || [ -e "$BACKUP_DIR/uploads-$stamp.tar.gz" ]; then
  stamp="$stamp-$$"
fi

# The dump comes last: where there is a dump, the set is complete.
mv "$staging/uploads.tar.gz" "$BACKUP_DIR/uploads-$stamp.tar.gz" || fail "Storing the backup failed"
mv "$staging/database.dump" "$BACKUP_DIR/database-$stamp.dump" || {
  rm -f "$BACKUP_DIR/uploads-$stamp.tar.gz"
  fail "Storing the backup failed"
}
dump="$BACKUP_DIR/database-$stamp.dump"
uploads="$BACKUP_DIR/uploads-$stamp.tar.gz"

if ! find "$BACKUP_DIR" -maxdepth 1 -type f \( -name 'database-*.dump' -o -name 'uploads-*.tar.gz' \) \
  -mmin "+$((BACKUP_KEEP_DAYS * 1440))" -delete; then
  write_status failed "The backup was made, but deleting old files failed"
  echo "Backup done, but deleting old files failed: $dump, $uploads" >&2
  exit 2
fi

if ! in_app rm -rf "$SNAPSHOT_DIR"; then
  write_status failed "The backup was made, but removing the temporary uploads failed"
  echo "Backup done, but removing the temporary uploads failed" >&2
  exit 2
fi
snapshot_removed=true

write_status ok "" || {
  echo "Backup done, but the status file could not be written: $dump, $uploads" >&2
  exit 3
}
echo "Backup done: $dump, $uploads"
