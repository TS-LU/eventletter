# 0024. Download of the full backup

- Status: Proposed
- Date: 2026-12-12

## Context

The page "Backups" (ADR 0020) shows when the last backup ran. Operators also
want to take a copy of it along, for example to keep it off the server. The
file holds all personal data of the members and the password hashes of the
users, so it must not be easy to take by accident or by somebody who found an
open session.

Today the application cannot read backups: it reads only the status file, and
the dumps can be read by the operating system user of the backup script only.
That is on purpose (ADR 0020: the application must not be able to damage or
leak a backup).

## Options

1. **The script prepares a copy.** `ops/backup.sh` puts an encrypted copy of
   the latest backup (database dump and uploads) into a folder that the
   application can read but not change. The application only hands it out.
2. **The application makes the dump** (`pg_dump` from inside). Needs the
   database tools, rights on the database and free disk space in the
   container, and puts the whole data in the reach of the application.
3. **No download.** Operators copy the backup from the server themselves.

## Decision

Option 1, built after the code check (roadmap 0.5.2). Option 3 stays possible
and is the default: without the folder nothing is offered.

- Only administrators. The page asks for the password again and, where the user
  has a second factor or a passkey, for a code or the passkey.
- The file is encrypted before it reaches the folder, with a passphrase that
  the administrator enters at the download, not stored on the server. The file
  is never offered unencrypted.
- A warning says what the file contains. The answer carries
  `Cache-Control: no-store`.
- Every download is written to a log, the owner of the instance gets an email,
  and downloads are limited in number per hour.
- Restoring a backup stays a task on the server.

## Consequences

- The backup script gets a second output and a key handling that need a guide
  in `docs/backup.md`.
- The application gets read access to one more folder, and no write access to
  backups.
- An instance without the folder shows no download.
