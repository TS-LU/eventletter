# 0019. Settings of a project in tabs

- Status: Accepted
- Date: 2026-12-12

## Context

The page "Project settings" of Keila holds the name of the project and the
button to delete it. Everything else a project needs to set lives on pages of
its own (theme, senders, reminders of event types) or does not exist: the
language and the texts of new emails, defaults for sending, and settings for
appointments and polls. The table `projects` has only a name and a group.

Constraints: ADR 0008 and ADR 0018 (own tables and modules, few marked changes
to Keila files), a phone must be able to use the pages (tabs that work
without JavaScript, targets of at least 44 px).

## Options

1. **New columns on `projects`.** Easy to read, but changes a Keila table
   and every upstream migration of that table.
2. **One table `project_settings` of our own**, one row per project, typed
   columns, empty means "use the default".
3. **A key-value table.** Flexible, but no types, no defaults in the schema,
   and every read needs parsing.

## Decision

Option 2. The table `project_settings` has one row per project, created on
the first save. The page has its own controller with one URL per tab
(`/projects/:id/settings/:tab`); every tab is a page of its own and works
without JavaScript. Keila's page for the name and for deleting the project,
the theme page and the senders keep their addresses and are linked from the
tab "General". Defaults that need a change in Keila code are single marked
lines, listed in `docs/upstream.md`.

Tabs: General; Texts (language of new emails, footer text, signature);
Sending (default sender and layout); Appointments and polls (time zone and
language of new events and polls); Data follows with a later release. Not in
the settings: logo and colours (theme), mail server data, roles, everything
that belongs to the whole instance.

Defaults only fill the gaps. Keila already starts a new campaign with the
sender and layout of the previous one, and a new poll with the values of the
last poll or event; the project defaults apply when there is no previous one.
A new event starts with the time zone, language and sender of the project
unless its event type sets its own. A sender or layout must belong to the
project, and the language of events and polls follows the language of the
texts when it is not set itself. Reply address, language of new contacts,
reply deadline and reminders stay with the sender, the event type and the
event.

The texts are per project, not per template: a club has one signature and one
footer. They apply to new visual emails and never change an existing email.
Since 0.3.12 they also end the emails of events and date polls without a
Keila template of their own; a template brings its own closing.

## Consequences

- No change to Keila tables; the migration only adds a table.
- Later tabs add columns to `project_settings` with a default, so old rows
  stay valid.
- A project written in Luxembourgish gets its footer sentence from the
  catalog `editor` in `lb`, without a Luxembourgish interface.
