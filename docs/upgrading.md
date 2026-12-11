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

## Notes per version

Each release lists what an operator has to do. Migrations run on start and
only add tables and columns, so they do not change existing data.

### 0.3.4

- No new migrations, no new variables. Replace the image version and restart.
- New API endpoints for event types and events ([api.md](api.md)). Existing
  API keys work with them; a key gives full access to its project.

### 0.3.3

- No new migrations, no new variables. Replace the image version and restart.
- Date polls: the new-poll screen is one page now; the earlier steps still
  work. A poll whose date is chosen again tells the invitees about the change.
- Updated JavaScript packages (security fixes) are part of the image.

### 0.3.2

- **Backup first.** Five migrations run on the first start: group messages for
  events (`events_messages`, plus a link from event files to the message),
  notifications of date polls, campaign templates and their files, sending
  a campaign again to more recipients, and remarks and entered answers of date
  polls. They add tables and columns only.
- **`POLLS_ENABLED` is gone.** Date polls are always available. Remove the
  variable from `.env`; it is ignored.
- No new variables are needed.
- Optional: campaign drafts that you kept as templates can be turned into
  campaign templates, from **Campaign templates, From drafts** or on the command
  line, see [Campaign and event templates](content-templates.md).
- The menu has new entries (campaign templates, event templates). Keila's
  "Templates" are called "Layouts" in the interface; nothing is renamed in the
  database or in the REST API.

## Rolling back

Migrations can change the database in a way an older version cannot read.
To roll back, restore the backup taken before the upgrade, then set the old
version in `.env` and start again. Changing only the image version back is not
enough.
