#!/usr/bin/env bash
# Makes a backup of the database and of the uploads and writes a status file
# that the page "Backups" of EventLetter shows (ADR 0020, docs/backup.md).
#
# A run either adds a complete set of two files or nothing. Only one run at a
# time. Exit code: 0 done, 1 no backup was made, 2 the backup was made but
# cleanup failed, 3 the status file could not be written, 4 the backup was made
# but the encrypted copy for the download was not, 75 another run is in
# progress. Needs bash, flock and tar on the host, for the copy also age.
#
# Download in the browser (ADR 0024, docs/backup.md): if the file with the
# public keys exists, a run also puts one encrypted copy of its backup into a
# folder that the application can read. Without the file or without age there
# is no new copy, and there is never an unencrypted one.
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
#   BACKUP_RECIPIENTS_FILE  Public age keys, one per line. The copy for the
#                       download is made only if this file has a key. Without
#                       it, earlier copies are removed. Never put a private key
#                       on the server. Default: ./backup-recipients.txt
#   BACKUP_DOWNLOAD_DIR Folder for the encrypted copy. Mount it read-only into
#                       the container. It must be apart from BACKUP_DIR.
#                       Default: ./backup-download
#   AGE                 The age program, for example when cron does not find
#                       it. Default: age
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
BACKUP_RECIPIENTS_FILE="${BACKUP_RECIPIENTS_FILE:-./backup-recipients.txt}"
BACKUP_DOWNLOAD_DIR="${BACKUP_DOWNLOAD_DIR:-./backup-download}"
AGE="${AGE:-age}"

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
# off, ok or failed: the copy for the download, as the status file names it.
download_copy="off"
copy_tmp=""

size() {
  if [ -n "$1" ]; then stat -c %s "$1" 2>/dev/null || echo 0; else echo 0; fi
}

write_status() {
  # $1 status (ok|failed), $2 message. The file is replaced in one step so
  # that the application never reads half a file.
  local tmp
  tmp="$(mktemp "$BACKUP_STATUS_FILE.XXXXXX")" || return 1
  printf '{"status":"%s","finished_at":"%s","database_bytes":%s,"uploads_bytes":%s,"download_copy":"%s","message":"%s"}\n' \
    "$1" "$(date -u +%FT%TZ)" "$(size "$dump")" "$(size "$uploads")" "$download_copy" "$2" > "$tmp" &&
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
  [ -z "$copy_tmp" ] || rm -f "$copy_tmp"
  if [ -n "$staging" ]; then
    rm -rf "$staging"
    [ "$snapshot_removed" = true ] || in_app rm -rf "$SNAPSHOT_DIR"
  fi
}
trap cleanup EXIT
trap 'fail "The backup was interrupted"' HUP INT TERM

# Copies for the download in their folder. $@ narrows the choice. The slash
# lets find look into a folder that is a symbolic link.
remove_copies() {
  [ -d "$BACKUP_DOWNLOAD_DIR" ] || return 0
  find "$BACKUP_DOWNLOAD_DIR/" -maxdepth 1 -type f -name 'eventletter-backup-*.tar.age' "$@" -delete
}

# A file that cannot be read counts as wanted, so that it is reported.
copy_wanted() {
  [ -e "$BACKUP_RECIPIENTS_FILE" ] || return 1
  [ -f "$BACKUP_RECIPIENTS_FILE" ] && [ -r "$BACKUP_RECIPIENTS_FILE" ] || return 0
  grep -qvE '^[[:space:]]*(#|$)' "$BACKUP_RECIPIENTS_FILE"
}

copy_error() {
  echo "No encrypted copy for the download: $1" >&2
  return 1
}

# The messages never repeat a line of the file with the keys.
make_copy() {
  local backup_real download_real line
  [ -f "$BACKUP_RECIPIENTS_FILE" ] && [ -r "$BACKUP_RECIPIENTS_FILE" ] ||
    { copy_error "the file with the public keys cannot be read"; return 1; }
  if grep -q 'AGE-SECRET-KEY' "$BACKUP_RECIPIENTS_FILE"; then
    copy_error "the file with the public keys holds a private key. Remove it from the server and make a new key pair"
    return 1
  fi
  line='^[[:space:]]*(#.*|(age1[0-9a-z]+|ssh-(ed25519|rsa)[[:space:]]+[A-Za-z0-9+/=]+([[:space:]].*)?)[[:space:]]*)?$'
  if grep -qvE "$line" "$BACKUP_RECIPIENTS_FILE"; then
    copy_error "the file with the public keys has a line that is not a public key"
    return 1
  fi
  command -v "$AGE" > /dev/null 2>&1 ||
    { copy_error "age is not installed (setting AGE)"; return 1; }
  if [ ! -d "$BACKUP_DOWNLOAD_DIR" ]; then
    # The application reads the folder as another user.
    mkdir -p "$BACKUP_DOWNLOAD_DIR" && chmod 755 "$BACKUP_DOWNLOAD_DIR" ||
      { copy_error "the download folder cannot be created"; return 1; }
  fi
  backup_real="$(cd "$BACKUP_DIR" && pwd -P)" &&
    download_real="$(cd "$BACKUP_DOWNLOAD_DIR" && pwd -P)" ||
    { copy_error "the download folder cannot be opened"; return 1; }
  # The application must not reach the backups themselves.
  case "$download_real/" in
    "${backup_real%/}"/*) copy_error "BACKUP_DOWNLOAD_DIR must not be inside BACKUP_DIR"; return 1 ;;
  esac
  case "$backup_real/" in
    "${download_real%/}"/*) copy_error "BACKUP_DOWNLOAD_DIR must not contain BACKUP_DIR"; return 1 ;;
  esac

  copy_tmp="$(mktemp "$BACKUP_DOWNLOAD_DIR/.eventletter-backup.XXXXXX")" ||
    { copy_error "the download folder cannot be written"; return 1; }
  tar cf - -C "$BACKUP_DIR" "database-$stamp.dump" "uploads-$stamp.tar.gz" |
    "$AGE" -R "$BACKUP_RECIPIENTS_FILE" > "$copy_tmp" ||
    { copy_error "encrypting failed"; return 1; }
  [ "$(head -c 21 "$copy_tmp")" = "age-encryption.org/v1" ] ||
    { copy_error "age did not write an encrypted file"; return 1; }
  chmod 644 "$copy_tmp" && touch -r "$dump" "$copy_tmp" &&
    mv "$copy_tmp" "$BACKUP_DOWNLOAD_DIR/eventletter-backup-$stamp.tar.age" ||
    { copy_error "storing the copy failed"; return 1; }
  copy_tmp=""
  remove_copies ! -name "eventletter-backup-$stamp.tar.age" ||
    { copy_error "older copies could not be deleted"; return 1; }
}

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

if ! find "$BACKUP_DIR/" -maxdepth 1 -type f \( -name 'database-*.dump' -o -name 'uploads-*.tar.gz' \) \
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

finish_status() {
  write_status ok "" || {
    echo "Backup done, but the status file could not be written: $dump, $uploads" >&2
    exit 3
  }
}

# The backup is complete here. The status says so before the copy for the
# download is made, so that nothing about the copy can turn it into a failure.
! copy_wanted || download_copy="failed"
finish_status
# Left over from a run that was killed. No other run is active here.
rm -f "$BACKUP_DOWNLOAD_DIR"/.eventletter-backup.*

if [ "$download_copy" = off ]; then
  # Switched off: no copy stays behind.
  remove_copies || echo "An old copy for the download could not be deleted" >&2
  echo "Backup done: $dump, $uploads"
  exit 0
fi

trap 'echo "Backup done, but the encrypted copy was interrupted" >&2; exit 4' HUP INT TERM
# The copy is kept no longer than the backups, also when no new one can be made.
remove_copies -mmin "+$((BACKUP_KEEP_DAYS * 1440))" ||
  echo "An old copy for the download could not be deleted" >&2
echo "Backup done: $dump, $uploads"
make_copy || exit 4
download_copy="ok"
finish_status
