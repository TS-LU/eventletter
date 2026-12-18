#!/bin/sh
# Eventletter: the container starts as root only to hand the uploads to the
# unprivileged user, then the application runs as that user.
set -eu

if [ "$(id -u)" = "0" ]; then
  dir="${USER_CONTENT_DIR:-}"

  # Volumes of earlier versions belong to root.
  case "$dir" in
    /?*)
      mkdir -p "$dir"
      find "$dir" -xdev ! -user 1001 -exec chown -h 1001:0 {} +
      ;;
  esac

  exec su-exec default /opt/app/bin/keila "$@"
fi

exec /opt/app/bin/keila "$@"
