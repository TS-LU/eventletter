# 0024. Download of the full backup

- Status: Accepted
- Date: 2026-12-22 (proposed 2026-12-12)

## Context

The page "Backups" (ADR 0020) shows when the last backup ran. Operators also
want to take a copy of it along, for example to keep it off the server. The
file holds all personal data of the members, the password hashes of the users
and the access data of the senders, so it must not be easy to take by accident
or by somebody who found an open session.

The application cannot read backups: it reads only the status file, and the
dumps can be read by the operating system user of the backup script only. That
is on purpose (ADR 0020: the application must not be able to damage or leak a
backup).

## Options

1. **The script prepares a copy.** `ops/backup.sh` puts an encrypted copy of
   the latest backup (database dump and uploads) into a folder that the
   application can read but not change. The application only hands it out.
2. **The application makes the dump** (`pg_dump` from inside). Needs the
   database tools, rights on the database and free disk space in the
   container, and puts the whole data in the reach of the application.
3. **No download.** Operators copy the backup from the server themselves.

For the encryption in option 1:

- **A public key on the server** (`age`). The script can encrypt without a
  secret. The private key never comes near the server.
- **A passphrase entered at the download.** The first draft of this record
  said so, and also that the file is encrypted before it reaches the folder.
  Both together do not work: the script runs from cron and does not know the
  passphrase. Encrypting inside the application would need a readable copy in
  its reach.
- **A passphrase in a file on the server.** A secret on the server that opens
  every copy.

## Decision

Option 1 with a public key. Option 3 stays possible and is the default: without
the key file nothing is offered.

- **Script.** If `backup-recipients.txt` holds a public `age` key, a run
  encrypts its own dump and uploads into one file in `backup-download`. Only
  the newest copy stays, never longer than the backups. Without a key, without
  `age` or after an error there is no new copy, and never an unencrypted one.
  The backup itself and its status stay as they are; exit code 4 reports a
  missing copy. A file with a private key is refused.
- **Application.** It reads the folder and hands out the newest file that has
  the name of the script and starts like an `age` file. It cannot decrypt it.
- **Who.** Only administrators of the instance. The page asks for the password
  again and, with two-factor sign-in, for a code from the app or a recovery
  code (ADR 0013). There is no separate step with a passkey: passkeys are only
  added on top of the authenticator app (ADR 0014), so a code always exists.
- **Limit.** Three downloads per hour for the whole instance.
- **Notice.** Every administrator gets an email about every download. The
  application has no separate owner of the instance.
- **Log.** Account, time and result (downloaded, wrong password or code, limit
  reached) of every attempt. Once too many attempts lock the password check
  (ADR 0013), further ones are not written, so that nobody can fill the log.
  The page shows ten entries and keeps places for downloads and for refusals.
  Entries are deleted after **12 months**.
- The page warns what the file contains. The answer carries
  `Cache-Control: no-store`. The demo instance locks the download.
- The setting `EXPORTS` (ADR 0025) does not apply: the download is switched on
  on the server, by whoever can read the backups there anyway.
- Restoring a backup stays a task on the server.

## Consequences

- The host needs `age` for the copy. The application needs nothing new.
- The operator keeps the private key. Without it the downloaded copies cannot
  be opened; the backups on the server are not affected.
- The copy takes the space of one more backup.
- A new table `backup_download_log`.
- The application gets read access to one more folder, and no write access to
  backups.
