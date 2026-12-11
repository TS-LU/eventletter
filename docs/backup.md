# Backup and restore

Back up two things: the database and the uploads volume. Keep the `.env`
file with `SECRET_KEY_BASE` as well, in a separate safe place: links,
signatures and the encrypted secrets of two-factor sign-in
([two-factor.md](two-factor.md)) depend on it.

## Backup

```sh
docker compose exec -T db pg_dump -U eventletter -Fc eventletter > eventletter-$(date +%F).dump
docker compose run --rm -v "$PWD":/backup --entrypoint tar eventletter \
  czf /backup/uploads-$(date +%F).tar.gz -C /data uploads
```

Run the backup from cron at a fixed time. Keep 7 days locally and copy the
backups off the server. Store the dumps in a directory that only root can read
(mode 700).

Store backups encrypted and outside the server. They contain personal data.

## Restore

```sh
docker compose stop eventletter
docker compose exec -T db pg_restore -U eventletter -d eventletter --clean --if-exists < eventletter-YYYY-MM-DD.dump
docker compose run --rm -v "$PWD":/backup --entrypoint tar eventletter \
  xzf /backup/uploads-YYYY-MM-DD.tar.gz -C /data
docker compose start eventletter
```

Restore with the same `SECRET_KEY_BASE`. With a different one, users who
turned on two-factor sign-in have to sign in with a recovery code and set it
up again.

Test a restore on a separate test instance at least once, before you rely on it.
