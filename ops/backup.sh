#!/usr/bin/env bash
# Makes a backup of the database and of the uploads and writes a status file
# that the page "Backups" of EventLetter shows (ADR 0020, docs/backup.md).
#
# Run it from cron on the host, in the folder of the compose file, for example:
#   15 3 * * *  cd /srv/eventletter && ./backup.sh
#
# Settings (environment variables, all optional):
#   BACKUP_DIR          Where the files go. Default: ./backups
#   BACKUP_KEEP_DAYS    How many days to keep. Default: 7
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
set -u -o pipefail

BACKUP_DIR="${BACKUP_DIR:-./backups}"
BACKUP_KEEP_DAYS="${BACKUP_KEEP_DAYS:-7}"
BACKUP_STATUS_FILE="${BACKUP_STATUS_FILE:-./backup-status/backup-status.json}"
DB_SERVICE="${DB_SERVICE:-db}"
DB_USER="${DB_USER:-eventletter}"
DB_NAME="${DB_NAME:-eventletter}"
APP_SERVICE="${APP_SERVICE:-eventletter}"
UPLOADS_PATH="${UPLOADS_PATH:-/data/uploads}"

umask 077
mkdir -p "$BACKUP_DIR"

# The application reads the status folder as another user.
status_dir="$(dirname "$BACKUP_STATUS_FILE")"
if [ ! -d "$status_dir" ]; then
  mkdir -p "$status_dir" && chmod 755 "$status_dir"
fi

stamp="$(date +%F-%H%M)"
dump="$BACKUP_DIR/database-$stamp.dump"
uploads="$BACKUP_DIR/uploads-$stamp.tar.gz"

write_status() {
  # $1 status (ok|failed), $2 message. The file is replaced in one step so
  # that the application never reads half a file.
  local tmp
  tmp="$(mktemp "$BACKUP_STATUS_FILE.XXXXXX")"
  printf '{"status":"%s","finished_at":"%s","database_bytes":%s,"uploads_bytes":%s,"message":"%s"}\n' \
    "$1" "$(date -u +%FT%TZ)" \
    "$(stat -c %s "$dump" 2>/dev/null || echo 0)" \
    "$(stat -c %s "$uploads" 2>/dev/null || echo 0)" \
    "$2" > "$tmp"
  chmod 644 "$tmp"
  mv "$tmp" "$BACKUP_STATUS_FILE"
}

fail() {
  rm -f "$dump" "$uploads"
  write_status failed "$1"
  echo "Backup failed: $1" >&2
  exit 1
}

docker compose exec -T "$DB_SERVICE" pg_dump -U "$DB_USER" -Fc "$DB_NAME" > "$dump" \
  || fail "Dumping the database failed"
[ -s "$dump" ] || fail "The database dump is empty"

docker compose exec -T "$APP_SERVICE" tar czf - -C "$(dirname "$UPLOADS_PATH")" "$(basename "$UPLOADS_PATH")" > "$uploads" \
  || fail "Packing the uploads failed"

find "$BACKUP_DIR" -maxdepth 1 -type f \( -name 'database-*.dump' -o -name 'uploads-*.tar.gz' \) \
  -mtime "+$BACKUP_KEEP_DAYS" -delete

write_status ok ""
echo "Backup done: $dump, $uploads"
