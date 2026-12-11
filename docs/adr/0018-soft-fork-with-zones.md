# 0018. Soft fork with zones

- Status: Accepted
- Date: 2026-12-11

## Context

EventLetter started as a fork of Keila 0.40.2 that stays easy to update
([ADR 0001](0001-fork-keila-with-in-tree-events.md),
[ADR 0008](0008-keep-the-fork-easy-to-update.md)). EventLetter now has its own
roadmap (menu, assistants, visual editor, groups, roles, polls, registration)
and the update rules of ADR 0008 cost detours: a rename only in the
translations, a menu in a second template, a new table where a column would
do, and a review of every change to a Keila file.

Facts, measured on 2026-12-11 against the branch `upstream` (Keila 0.40.2):

- Keila `lib` has 337 files and about 31,500 lines. EventLetter adds 196 files
  and about 27,100 lines of its own. EventLetter changes 50 Keila `lib` files,
  about 350 lines of Keila code in total.
- EventLetter calls the Keila contexts for sending and contacts a lot
  (Mailings in 47 of our files, Projects in 28, Contacts in 15).
- Keila is maintained mostly by one person: 351 of the 405 commits of the last
  twelve months. It had 12 releases in that time. The last three (0.40.0 to
  0.40.2) fixed security problems, among them several stored cross-site
  scripting problems in forms and campaigns, and problems in dependencies.
- No Keila release has been merged yet, because the base is the newest release.
  The cost of a merge is not measured.

## Options

1. **Stay update-safe** (ADR 0008 unchanged). Predictable merges, but the
   product is built with the handbrake on.
2. **Soft fork with zones.** Free in the interface and in our own data, close
   to Keila in the technical core, security fixes taken over on purpose.
3. **Hard fork with renaming** (modules `Keila.*` to `EventLetter.*`, app name,
   Gettext domains, release name). Full freedom, but we would own about 31,500
   lines of foreign code and its security, and a merge would no longer be
   possible. Queued background jobs store module names, and operator commands
   such as `bin/keila rpc` change.

## Decision

Option 2. The code is divided into three zones.

**Green: ours.** Own modules, tables, templates, pages, menu, theme, CSS,
translations, documentation, tests. No consideration for Keila.

**Yellow: Keila's interface.** Templates, views, components, LiveViews and
controllers of the screens, the router, scripts and styles, translations of
Keila's strings, Keila's tests. Changes are allowed, also larger ones such as
rebuilding a form or the menu. Each touched file is listed in
[docs/upstream.md](../upstream.md) with the reason. Conflicts are solved when
a Keila release is merged. Where we replace a screen completely, we remove it
from the router and the menu, and delete the Keila files in a pull request of
their own, so that a later merge keeps them deleted.

**Red: Keila's core.** Sending and delivery (delivery worker, sender adapters),
rendering of emails, Liquid and HTML cleaning, contacts and tracking, sign-in,
sessions, tokens and permissions, public forms, unsubscribe and opt-in links,
the API, uploads, and the mailer. The paths are listed in docs/upstream.md.
Changes only when needed, small, with a test, and marked in the list. Security
fixes of Keila for these areas are always taken over. Where a change could
help Keila too, we offer it upstream.

Further rules:

1. From ADR 0008 stay: own modules, tables and migrations for new features
   (a column in a Keila table only when a separate table is clearly worse, in a
   migration of its own), own Gettext domains for new strings, own tests, and
   the list of touched Keila files. In the green and yellow zones the rules
   "small hooks only", "no drive-by changes" and "no renaming" no longer apply.
2. **No renaming of modules now.** `Keila.*`, the app name and the release name
   stay. The decision is revisited when a trigger below applies.
3. **Keila day, once a month:** read the Keila changelog and the commits since
   the last entry. Sort each change as security, fix or feature. Security fixes
   are looked at within a week of the release and do not wait for the monthly
   day. Decide per release to merge it, to cherry-pick single changes, or to
   skip it, and write one entry in [docs/upstream-log.md](../upstream-log.md),
   also for "skipped, because ...". The workflow `upstream-check.yml` opens an
   issue when a new Keila release exists.
4. **Maintenance day, once a month**, independent of Keila: `mix hex.audit`,
   `mix hex.outdated`, `npm audit` in `assets`, rebuild the image on the current
   Elixir and Erlang base, and publish a patch release when something relevant
   to security changed. Dependency updates no longer wait for a Keila release.
5. Core knowledge stays documented: a short map of the Keila core (data flow of
   a campaign, sending, tracking, sign-in, forms) in `docs/`, a test for every
   change in the red zone, and an independent review of the code once a year.

Triggers to consider a hard fork (option 3), checked on the Keila day:

- Keila publishes nothing for six months while known security problems stay
  open, or declares the project finished.
- Two merges in a row cost a working day or more than about 15 conflicting files.
- We have replaced most of the red zone ourselves, so a merge brings little.
- A second maintainer with Elixir experience looks after the core.

Back to option 1 only if Keila introduces an extension system or events.

## Consequences

- Menu, assistants, the visual editor, groups, roles and the project settings
  can change Keila templates directly instead of going around them.
- A hard fork stays possible at any time; the way back does not.
- More conflicts at a Keila merge in the yellow zone, accepted for the freedom.
- The security work of the red zone stays with Keila as long as we follow it, so
  the Keila day and the maintenance day are fixed duties, not optional.
- The license does not change: AGPL-3.0-or-later, the notice "Based on Keila"
  and the link to the source of the running version stay.
