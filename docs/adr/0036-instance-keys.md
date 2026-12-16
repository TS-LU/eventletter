# 0036. Instance keys and operations endpoints

- Status: Accepted
- Date: 2026-12-16

## Context

Whoever runs an instance has to watch it, back it up, update it and sometimes
stop it from sending, for example after restoring a backup. The only interface
so far is the API of a project, which reads and changes personal data.

## Options

1. Give project keys additional rights.
2. A sign-in of an administrator for scripts.
3. Keys of their own for the instance, with rights that reach no personal data.

## Decision

Option 3.

- A key has its own scope and prefix (`eli_`) and is only accepted below
  `/api/admin/v1`. Project keys are not accepted there.
- Rights: `status`, `metrics`, `sending`, `maintenance`. No right for contacts,
  campaigns, senders, users, projects, keys or backups.
- The key always ends (30, 90 or 365 days). Only its hash is stored.
- Off by default (`ADMIN_API_ENABLED`). HTTPS only, no CORS, limits per key and
  per address.
- A history of what changed, without addresses.

## Consequences

A stolen key can at most read numbers, stop the sending or switch on the
maintenance mode, and every change is visible in the history. The counts for the
limits are kept in memory, which fits one application container.
