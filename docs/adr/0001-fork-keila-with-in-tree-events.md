# 0001. Fork Keila and build events as an in-tree module

- Status: Accepted
- Date: 2026-12-10

## Context

Clubs and associations need newsletters and event invitations with replies in
one tool, with one login and one set of contacts. Keila covers newsletters,
contacts, forms and sending, but has no events.

Findings from the upstream code (Keila 0.40.2, tag `v0.40.2`, commit `d5f83d3`,
released 2026-11-04; `main` checked at `8ead501`, 2026-12-07):

- **License:** AGPL-3.0-or-later (`LICENSE.md`, `README.md`). The Keila logo and
  the `extra/` directory are excluded from the license. `extra/README.md`
  forbids using or modifying that code.
- **No plugin system.** There is no extension API. The only switch is
  compile-time: `mix.exs` adds `extra/` to the compile paths when
  `WITH_EXTRA=1`, and `Keila.if_extra/1` / `Keila.if_cloud/1` macros include
  Keila Cloud code. This is meant for Keila Cloud, not for third parties.
- **No events, RSVP or calendar code.** A search in `lib/` for RSVP, iCal and
  `.ics` finds nothing. The upstream issue tracker and website show no planned
  events feature (checked 2026-12-10).
- **Stack:** Elixir 1.20 / OTP 29, Phoenix 1.7 with LiveView 1.1, Ecto 3.14,
  PostgreSQL 14+, Oban 2.24 for background jobs (cron in `config/config.exs`),
  Swoosh and `gen_smtp` for email, Gettext for translations, `tz` for time zones.
- **Structure:** contexts in `lib/keila/<area>` (accounts, auth, contacts,
  mailings, projects, templates, ...), web layer in `lib/keila_web`
  (controllers, LiveViews, templates). Data is scoped by project.
  64 migrations in `priv/repo/migrations`.
- **Sending:** campaigns are delivered by Oban workers
  (`Keila.Mailings.DeliveryWorker`) through per-project senders, with rate limits.
  Transactional messages exist (`Keila.Mailings.TransactionalMessage`).
- **Translations:** English, German and French are maintained upstream
  (`priv/gettext/{de,fr}`; about 20 of 675 strings in `default.po` untranslated).
- **Packaging:** `ops/Dockerfile` builds a release image. `ops/docker-compose.yml`
  is marked as not production ready.

## Options

1. **Use an official events feature.** Not available.
2. **External events service connected through the Keila API.** Needs a second
   login and user interface, and contact data synced between two systems.
   Violates the goal of one tool and one set of contacts.
3. **Plugin for Keila.** Not possible without a plugin API. Building one would be
   a large change to Keila itself.
4. **Fork Keila and add events as a separate module inside the code base.**

## Decision

Option 4. EventLetter is a fork of Keila. Events are built as a new, separate
module that reuses Keila's projects, contacts, segments, senders, Oban jobs,
authorisation and user interface components.

Rules for the fork:

- New code goes into new modules: `lib/keila/events/` (context `Keila.Events`),
  `lib/keila_web/live/event_*` and `lib/keila_web/controllers/event_*`,
  migrations with their own prefix in the file name.
  The `Keila` namespace is kept, so upstream merges stay simple.
- Changes to existing Keila files are limited to hooks: router entries, menu
  entries, `config.exs` cron entries, translations.
- Upstream releases are **merged** into `main` (no rebase), so that published
  history is never rewritten. The `upstream` branch tracks the Keila release in use.
- The build never uses `WITH_EXTRA` or `KEILA_CLOUD`. The `extra/` directory and
  the Keila logo are removed from the tree.
- The product name in the user interface becomes "EventLetter".
  Credits to Keila stay in the footer, `NOTICE.md` and the documentation.
- EventLetter keeps the Keila database schema compatible, so that an existing
  Keila instance can switch to EventLetter. Event tables are added, existing
  tables are not changed.

Data model, reply logic and security rules of the events module are described
in a separate ADR before the code is written.

## Consequences

- Every Keila release must be merged and tested. Effort depends on how much
  upstream changes in the router, menu and layouts.
- EventLetter must publish its complete source code (AGPL section 13). The
  interface links to the repository.
- Security fixes from Keila must be merged quickly. `SECURITY.md` commits to that.
- If Keila adds a plugin API or its own events feature later, this ADR is reviewed.
