# 0028. Roles in a project

- Status: Accepted
- Date: 2026-12-13

## Context

Keila knows project members, who may do everything, and administrators of the
instance. Clubs, companies and teams want some people to prepare invitations
without being able to send them, helpers at the door who record attendance,
and people who only read the numbers.

## Options

1. **Keila's permission system** (groups, roles and permissions in `Auth`).
   It is made for this, but Keila does not use it inside projects, and a later
   version may give it another meaning.
2. **Checks in every controller.** Many Keila files would change, and a new
   route of Keila would be open to everybody.
3. **A table of roles and one plug** that decides for every route of a
   project, and refuses what is not listed.

## Decision

Option 3.

- Table `project_roles`, one row for a member who is not responsible.
- Four fixed roles, see [roles.md](../roles.md).
- `KeilaWeb.EventletterPermissions` maps each controller action to a
  permission. An action that is not listed needs the responsible role.
- What comes over the connection of the open campaign editor is checked
  again, with the role of that moment (`KeilaWeb.CampaignSendGuard`).
- The REST API accepts keys of responsible members only.
- Members are added by administrators, because adding by email address tells
  whether an account exists.

## Consequences

- A new route of Keila or EventLetter is closed to the other roles until it is
  listed.
- Other pages that stay open over a connection (senders, forms, contact
  groups, import) are checked when they are opened. A role that is taken away
  applies to them at the next page load.
- Hiding contacts of one project from a member is not part of this. Separate
  projects do that.
