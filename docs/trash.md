# Trash

Each project has a trash: **Project → Trash** in the menu. Design:
[ADR 0015](adr/0015-trash.md).

## What goes to the trash

| Deleted item | What comes back | What does not come back |
|---|---|---|
| Contact | Email, name, status, custom data | Activity log; links to events and polls where the contact was invited |
| Campaign | Subject, content, settings, sender, layout, segment, groups, as a draft | Sent emails, statistics, tracking, attachments |
| Event draft | Content, settings, planned invitees, reminder rules | Files, change history |
| Date poll draft | Content, options, invitees | Nothing else is stored for a draft |

Deletions through the REST API and bulk deletes in the contact or campaign
list also go to the trash. A sender, layout, segment, event type, series or
contact that was deleted in the meantime is left empty.

The remarks a deleted contact wrote in polls are removed at once and do not
come back with the contact.

Not in the trash: senders, API keys, users, dossiers and whole
projects. A CSV import
deletes no contacts; with "replace" it overwrites the values of existing
contacts, and the old values are not kept.

## Restore or delete for good

An entry stays 30 days. The variable `TRASH_DAYS` changes this for the
instance, and a project can set fewer days on the tab "Data" of its settings.
The number counts when an item is deleted. The list shows how many days are
left. Per entry:

- **Restore** puts the item back under its old id, so old links work again.
  A contact is not restored while another contact of the project has the
  same email address: delete or change that contact first.
- **Delete for good** removes the entry at once, after a confirmation. Use
  it when personal data has to be removed now.

Several entries can be selected and restored or deleted together.

## Deleting a project

Deleting a project removes its trash as well. The page for deleting a project
says so.

## Backups

Entries are part of the database and so of every backup made while they are
in the trash.
