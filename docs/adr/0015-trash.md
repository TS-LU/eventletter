# 0015. Trash for deleted items

- Status: Accepted
- Date: 2026-12-11

## Context

Deleting a contact, a campaign, an event draft or a date poll draft cannot
be undone. A wrong click in the contact list or a bulk delete with the wrong
filter loses data that a club has to type in again. Organisers asked for a
trash from which deleted items can be restored.

Constraints: ADR 0008 (own modules, few and marked changes to Keila files),
upstream updates must stay easy to merge, the nightly database backup of the
server is not a replacement because restoring it resets the whole instance.

## Options

1. **Soft delete:** a `deleted_at` column on every table and a filter in every
   query. Restores everything, but changes many Keila queries and every
   upstream query added later would show deleted rows.
2. **Copy into a trash table before deleting:** one table, one marked line in
   each delete function of Keila, own code for the rest. Restores the item
   and its own rows, not what other tables kept about it.
3. **No trash, only the server backup.** No code, but restoring one contact
   means restoring the whole database.

## Decision

Option 2.

- Table `trash_entries`: project, kind (`contact`, `campaign`, `event`,
  `poll`), item ID, label, a JSON copy of the rows (`to_jsonb`), deleted at,
  expires at (30 days later). Entries are removed with their project.
- The copy is made in the delete functions, so the web interface, the REST
  API and bulk deletes are all covered: `Contacts.delete_contact/1` and
  `Contacts.delete_project_contacts/2` (per chunk of 5000, in the same
  transaction), `Mailings.delete_campaign/1` and
  `Mailings.delete_project_campaigns/2`, and the own functions
  `Events.delete_event/1` and `Polls.delete_poll/1`.
- What is copied: the contact; the campaign; the event draft with its planned
  participants and reminder rules; the poll draft with its options and
  participants.
- Restore inserts the rows again with `jsonb_populate_recordset`, under the
  same IDs, so links to the item work again. References to a sender, layout,
  segment, event type, series or contact that no longer exists are left
  empty. A campaign comes back as a draft. A contact is not restored while
  another contact of the project has the same email address. Restore and
  delete only find entries of the current project.
- Not kept: activity log of a contact, sent emails, statistics and tracking
  of a campaign, campaign attachments, files and change history of an event.
  The trash page and the documentation say so.
- Not in the trash: senders, API keys, users and projects. Deleting a project
  says that nothing goes to the trash. A CSV import deletes no contacts; the
  values it overwrites with "replace" are not kept.
- A daily Oban job (`Keila.Trash.PurgeWorker`, 02:45) deletes expired entries.
  Entries can also be deleted for good by hand, one by one or as a
  selection.

Addition from 2026-12-22: closed and archived polls can be deleted, too. The
copy then holds the answers of the invited people and which emails they got, so
that a click by mistake costs nothing. It does not hold remarks (they are
removed at once when their contact is deleted) or the answers to an open date
poll (these people were told a date for the deletion). Rows are copied by their
number, because their place in the table could tell in which order people
answered an anonymous poll.

## Consequences

- Deleted personal data stays in the database for up to 30 days longer and
  is part of the backups made in that time. An organiser who has to remove
  data at once deletes the entry from the trash as well.
- A column added to a copied table later is empty (NULL) when an older entry
  is restored. If the column needs a value, the restore stops with a message
  and the entry stays in the trash.
- Keila's own tests of the delete functions keep passing, because the copy
  does not change what is deleted.
