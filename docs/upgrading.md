# Upgrading

1. Read the release notes in [CHANGELOG.md](../CHANGELOG.md), especially
   *Breaking Changes*.
2. Make a backup (see [backup.md](backup.md)) and check that it is complete.
3. Set the new version in `.env`: `EVENTLETTER_VERSION=x.y.z`
4. Pull and restart:

   ```sh
   docker compose pull
   docker compose up -d
   docker compose logs -f eventletter
   ```

Database migrations run automatically on start.

## Rolling back

Migrations can change the database in a way an older version cannot read.
To roll back, restore the backup taken before the upgrade, then set the old
version in `.env` and start again. Changing only the image version back is not
enough.
