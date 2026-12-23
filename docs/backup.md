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

The host needs `bash`, `flock` and `tar`, for the download in the browser
also `age`. Copy it
next to your `compose.yaml` and run it from cron in that folder:

```sh
15 3 * * *  cd /srv/eventletter && ./backup.sh
```

The compose file in `deploy/` mounts the folders `backup-status` and
`backup-download` read-only into the application and sets
`BACKUP_STATUS_FILE` and `BACKUP_DOWNLOAD_DIR`; the application cannot reach
the backups in `backups`. Administrators then see on the page "Backups" (menu
"Account and info") when the last backup ran, and whether it worked. The page
shows "too old" after 36 hours without a successful run. It cannot start,
change or delete a backup, and it shows no paths or secrets. Without the
variable the page says that backups are not set up.

The names of the services and the database are set with the variables
`DB_SERVICE`, `DB_USER`, `DB_NAME`, `APP_SERVICE` and `UPLOADS_PATH`; the
defaults fit `deploy/compose.yaml`. The script does not copy the files off the
server; do that with the tool you already use.

### Download in the browser

Off unless you set it up. It needs `ops/backup.sh` and the compose file of
`deploy/`; the script in the [Plesk guide](installation-plesk.md) does not
make the copy. Each run of `backup.sh` then also makes one
encrypted copy of its backup, and administrators can download it on the page
"Backups". The server only gets the public key, so neither the server nor the
application can open the copy.

1. **On your own computer, not on the server**, install
   [age](https://github.com/FiloSottile/age) and make a key pair:

   ```sh
   age-keygen -o eventletter-backup-key.txt
   ```

   The command prints the public key (`age1...`). Keep the file with the
   private key apart from the server and from the downloaded backups, for
   example in a password manager and a second safe place. Without it no copy
   can be opened.
2. On the server, install `age` (`apt install age` on Debian 12 or Ubuntu
   22.04 and later) and write the **public** key into `backup-recipients.txt`
   next to `backup.sh`, one key per line. A second key for a second person is
   possible.
3. Run `./backup.sh` once. It ends with exit code 0 and puts
   `eventletter-backup-DATE-TIME.tar.age` into the folder `backup-download`.
4. Download the copy on the page "Backups" and **try to open it once**:

   ```sh
   age -d -i eventletter-backup-key.txt -o backup.tar eventletter-backup-DATE-TIME.tar.age
   tar xf backup.tar
   ```

   This gives `database-DATE-TIME.dump` and `uploads-DATE-TIME.tar.gz`, the
   files of [Restore](#restore). Delete the decrypted files when you are done.

The page asks for the password again (and for a code with two-factor sign-in),
allows three downloads per hour for the whole instance, emails every
administrator about each one and keeps a log of the account, time and result
for 12 months.

If the script runs as a user that is not root, create the folder
`backup-download` for that user before you start the application.

The script makes no copy, keeps the backup and ends with exit code 4 when
`age` is missing, the key file holds something other than public keys, or the
copy cannot be written. A copy is deleted after `BACKUP_KEEP_DAYS` like the
backups. Delete `backup-recipients.txt` to switch the download off; the next
run removes the copy. The folders can be changed with `BACKUP_DOWNLOAD_DIR`
and `BACKUP_RECIPIENTS_FILE`, the program with `AGE` (cron may not find one in
`/usr/local/bin`).

The copy does not hold the `.env` file. A restore needs the same
`SECRET_KEY_BASE`, as described above.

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

### Open date polls after a restore

A backup brings back answers of [open date polls](polls.md#open-date-polls)
that were deleted after it was made, among them addresses whose time is over.
Repeat those deletions **before** you start the application. Run the commands
under [Restore](#restore) without the last one, which starts the application,
then:

```sh
docker compose run --rm eventletter eval 'Keila.ReleaseTasks.migrate()'
docker compose run --rm eventletter eval 'Keila.ReleaseTasks.purge_open_polls()'
```

The first command brings the restored database up to the version of the image,
the second deletes everything that is past its time, as the hourly job does. It
ends with an error when something could not be deleted; do not start the
application then.
Then repeat the deletions that organisers or the people themselves made since
the backup. The log of the application names them with the internal ids only,
for example `Answer npor_abc of the open poll npll_xyz deleted`. Search the log
for `of the open poll` since the time of the backup, then:

```sh
docker compose run --rm eventletter eval \
  'Keila.ReleaseTasks.delete_open_answers("npll_xyz", ["npor_abc", "npor_def"])'
docker compose run --rm eventletter eval \
  'Keila.ReleaseTasks.delete_open_answers("npll_xyz", :all)'
```

Use `:all` for a line `All 3 answers of the open poll npll_xyz deleted`. An id
that is reported as "not stored" was already gone. These lines are written at
`LOG_LEVEL=info`, the default. With a higher level they are missing, and a
restore cannot repeat single deletions. Keep the log at least as long as the
backups. With Docker, `docker compose logs eventletter` shows it, but a new
container starts with an empty log, so send the log to a place that lasts, for
example with a logging driver.

When all deletions are repeated, start the application:

```sh
docker compose start eventletter
```
