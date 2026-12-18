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

### Script and page "Backups"

The script `ops/backup.sh` does the two commands above, deletes files older
than `BACKUP_KEEP_DAYS` (full days, default 7) and writes the file
`backup-status/backup-status.json` after every run, also after a failure.

- A run adds a complete set, `database-DATE-TIME.dump` and
  `uploads-DATE-TIME.tar.gz`, or nothing. It never overwrites an earlier set.
- Only one run works at a time. A second one stops with exit code 75.
- The uploads are copied before and after the database dump, so the archive
  also has a file that was deleted during the run. The copy is made in the
  application container (`/tmp`, variable `SNAPSHOT_DIR`), which needs free
  space for it.
- Exit code 0: done. 1: no backup was made. 2: the backup was made, but old
  or temporary files could not be deleted. 3: the status file could not be written. Let
  cron or your monitoring report every other code than 0.

The host needs `bash`, `flock` and `tar`. Copy it
next to your `compose.yaml` and run it from cron in that folder:

```sh
15 3 * * *  cd /srv/eventletter && ./backup.sh
```

The compose file in `deploy/` mounts only the folder `backup-status`
read-only into the application and sets `BACKUP_STATUS_FILE`; the application
cannot reach the backups in `backups`. Administrators then see on the
page "Backups" (menu "Account and info") when the last backup ran, and
whether it worked. The page shows "too old" after 36 hours without a
successful run. It is read-only: it cannot start, change or delete a backup,
and it shows no paths or secrets. Without the variable the page says that
backups are not set up.

The names of the services and the database are set with the variables
`DB_SERVICE`, `DB_USER`, `DB_NAME`, `APP_SERVICE` and `UPLOADS_PATH`; the
defaults fit `deploy/compose.yaml`. The script does not copy the files off the
server; do that with the tool you already use.

## Export of a project

For one project, administrators find "Download the data of this project" on
the tab "General" of the project settings. The ZIP file holds the contacts,
emails, events, date polls and the lists of participants and results as CSV
files. It is only there when the project exports lists of people
(`EXPORTS=full`, see [configuration](configuration.md)), asks what it is for
and is written to the export log. It is meant to take the data along or to
open it in a spreadsheet. It
is not a backup: it has no images, files, layouts, senders or settings.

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
