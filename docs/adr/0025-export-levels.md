# 0025. Levels of exports

- Status: Accepted
- Date: 2026-12-12

## Context

Version 0.3.16 adds more exports (PDF, CSV, XLSX). Every export with names and
email addresses leaves the instance and its access rules behind. Data
protection by default (GDPR, article 25) asks that the default shares no more
than needed. Some instances have to export participant lists, others never
should.

The days in the trash are the other question of how long and how far data of
people goes, so both get one tab in the settings of a project.

## Options

1. **One switch for the instance.** Simple, but a single project with stricter
   rules forces them on all.
2. **A level for each project only.** A project could then loosen what the
   operator does not want.
3. **A level of the instance as the upper limit, stricter levels per project.**

## Decision

Option 3.

- `EXPORTS` is `off`, `summary` (default) or `full`. A value nobody knows
  counts as `off`.
- A project can only choose a level that is as strict or stricter. The level
  that applies is computed on every use, so lowering `EXPORTS` also lowers
  projects that had chosen more.
- Lists of people (participants of an event, results of a date poll, the ZIP
  of a project) need `full`, a purpose (proof, accounting, attendance) and,
  until there are roles, an administrator.
- Each such export is written to the table `export_log`: who, what, when and
  for what, without content. Changes of the level are written there too.
- Allowing more than before needs a confirmation in the form.
- `TRASH_DAYS` (default 30) is the longest a deleted item is kept; a project
  can set fewer days. The number counts when an item is deleted.
- The contact export of Keila stays as it is. It is how a project takes its
  own contacts along, and changing it would mean changing Keila.

## Consequences

- After the update, participant lists, poll results and the project ZIP are
  off until the operator sets `EXPORTS=full`.
- One migration that only adds columns and a table.
- The check "administrator" stays next to the level until roles arrive.
