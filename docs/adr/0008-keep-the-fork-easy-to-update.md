# 0008. Keep the fork easy to update

- Status: Accepted; partly superseded by [ADR 0018](0018-soft-fork-with-zones.md) (zones: the rules on small hooks, drive-by changes and renaming apply to the red zone only)
- Date: 2026-12-10

## Context

EventLetter follows Keila by merging its releases (ADR 0001). Keila is
maintained mostly by one person, so releases come irregularly, and security
fixes must reach us quickly. Every line we change in a Keila file is a
possible merge conflict. EventLetter already touches 39 Keila files (the list
is in [docs/upstream.md](../upstream.md)); most of them are legitimate
(branding, build, router, layouts), but the number must not grow without a
reason.

## Decision

New code follows these rules. Reviews check them.

1. **Own modules and tables.** New features live in their own contexts
   (`Keila.Events`, `Keila.Themes`, later `Keila.Polls`) with their own
   tables and migrations. We add columns to Keila tables only when a separate
   table would be clearly worse, and then as a separate migration.
2. **Small, marked hooks.** A change in a Keila file is a hook: a call into our
   module, a route, a menu entry or one template include, not logic. Mark it
   with a comment `# Eventletter:` (or the template equivalent) so that it is
   found and kept in a merge.
3. **Own translation domain.** Strings of our features go into their own
   Gettext domain (`events`, and `eventletter` for the rest), not into
   `default.po`. Existing entries in `default.po` stay, new ones go to the
   own domain.
4. **No drive-by changes.** No renaming, moving, reformatting or "cleaning up"
   in Keila files. Run the formatter only on files we own.
5. **Own tests.** Tests for our features are in separate files. Changes to
   Keila tests only where a hook requires it.
6. **Keep the list.** Every pull request that touches a Keila file adds or
   updates its line in the table of docs/upstream.md, with the reason.
7. **Shared code stays small.** If a feature needs more than a hook in a Keila
   file, prefer a behaviour or option in our module and a one-line call.
   Proposing a small, general hook to Keila itself is welcome.

### Monthly check for new Keila releases

A workflow (`.github/workflows/upstream-check.yml`) runs once a month and on
demand. It reads the latest Keila release and the base version in
`NOTICE.md`. If a newer release exists and no issue for it is open, it opens
the issue "Upstream Keila vX.Y.Z available". The merge itself is done as
described in docs/upstream.md. Security releases are merged with priority.

## Consequences

- Updates stay a half-day task with few conflicts.
- Some features need a little more structure (own hooks instead of editing
  in place).
- Existing deviations are listed in docs/upstream.md and can be reduced step by
  step, starting with the translation entries in `default.po` and the
  campaign editor.
