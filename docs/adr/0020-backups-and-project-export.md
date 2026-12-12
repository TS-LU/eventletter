# 0020. Backups page and export of a project

- Status: Accepted
- Date: 2026-12-12

## Context

Operators of small instances need two things. They want to see whether the
backup of last night ran, without logging in to the server. And a club that
leaves, or only wants its data in a spreadsheet, wants to take its contacts,
events and results along.

Constraints: ADR 0008 and ADR 0018 (own modules, few marked changes to Keila
files), no new dependency, no secrets in the application, and the application
must not be able to damage a backup.

## Options for the backups

1. **The application makes the backups** (`pg_dump` from inside the
   container, a schedule in Oban). Needs the database tools and write access
   to the backup target in the image, and a stuck job can hurt the web
   process.
2. **A script on the host makes the backups, the application only shows the
   result.** The script writes a status file; the page reads it.
3. **No page.** The operator watches the cron mail.

## Decision for the backups

Option 2. `ops/backup.sh` runs from cron on the host (dump of the database,
archive of the uploads, deleting old files) and writes a small JSON file,
replaced in one step, also after a failure. The setting `BACKUP_STATUS_FILE`
names the file; its folder, which holds nothing else, is mounted read-only into
the container. The page
"Backups" for instance administrators shows: last run, ok, too old (more than
36 hours), failed, unknown, or not set up. The page is read-only: it cannot
start, change or delete a backup, and it never shows paths or secrets.

## Options for the export

1. **One CSV per list**, as it exists for contacts, participants and poll
   results. Many downloads, nothing for the whole project.
2. **One ZIP file** with all lists of a project.
3. **A restorable archive** with a database extract. Needs a format and an
   importer; not what clubs ask for.

## Decision for the export

Option 2. The ZIP holds `contacts.csv`, `emails.csv`, `events.csv`,
`polls.csv`, one list of participants per event and one list of results per
poll, and a `README.txt` that says what is not in it. The file is built in
memory, which is fine for the size of clubs and teams. Only instance
administrators can download it, because it holds personal data, in line with
the exports of participants and results. The server logs only that an export
was made for a project id, never content. The file is sent with
`Cache-Control: no-store`. The link is on the tab "General" of the project
settings.

The ZIP is not a backup: it has no images, files, layouts, senders or
settings. Restoring an instance always uses a backup.

## Consequences

- No migration, no new table, no new dependency.
- Operators set up cron and the variable; without them the page says so.
- Contacts are loaded into memory for the ZIP. A project with hundreds of
  thousands of contacts needs a streaming ZIP; that is a later change.
- The rules for who may export what (setting `EXPORTS`, roles) follow with
  version 0.3.13 and replace the check "administrator".
