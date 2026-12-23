# Contributing to EventLetter

Thank you for your interest. This guide explains how to report problems,
suggest changes and submit code.

## Questions and ideas

Ask questions and share ideas in
[Discussions](https://github.com/TS-LU/eventletter/discussions). Use
[issues](https://github.com/TS-LU/eventletter/issues/new/choose) for bugs.
For security problems, follow [SECURITY.md](SECURITY.md) instead.

## Reporting bugs

Use the bug report template. Include the EventLetter version, how you run it
(Docker image tag, reverse proxy) and the steps to reproduce.
Do not post personal data, email addresses of real contacts, passwords or tokens.

## Pull requests

1. Open an issue first for larger changes, so we can agree on the approach.
2. Fork the repository and create a branch from `main`.
3. Keep changes small and focused. One topic per pull request.
4. Add or update tests. Run the checks below before you push.
5. Add an entry under `[Unreleased]` in [CHANGELOG.md](CHANGELOG.md). Every
   change a user or operator can notice needs one. If it adds a migration, a
   variable or a manual step, add a note to [docs/upgrading.md](docs/upgrading.md),
   and keep [docs/features.md](docs/features.md) and
   [docs/roadmap.md](docs/roadmap.md) up to date. Check the
   [README](README.md) too: a new main feature, a changed installation or a
   new screenshot belongs there.
6. Fill in the pull request template.

Pull requests are not merged here directly. Each release is published as
one commit that replaces the state of `main`, so a change merged in between
would be lost. After review and green CI, the maintainers take your change
over into the next release, name you in [CHANGELOG.md](CHANGELOG.md) and
close the pull request with a link to the release that contains it.

### Commit messages

- English, imperative mood, at most 72 characters in the subject
  (for example `Add reminder settings to event form`)
- Explain the reason in the body when it is not obvious

### Code style

EventLetter follows the conventions of Keila:

- `mix format` for Elixir
- `dprint fmt` for JavaScript, TypeScript and JSON
- New user-facing strings go through Gettext (`gettext/1`), with English as the
  source language

### Keeping the fork healthy

EventLetter follows Keila's security fixes and works freely on its own
features. The code is divided into zones
([ADR 0018](docs/adr/0018-soft-fork-with-zones.md)):

- **Green** (our own modules, pages, theme, translations, tests): free
- **Yellow** (Keila's screens, router, scripts, styles): changes allowed,
  list the file in [docs/upstream.md](docs/upstream.md) with the reason
- **Red** (Keila's core: sending, rendering, contacts, sign-in, forms, API):
  only when needed, small, with a test, and listed

Put new features in their own modules, tables and Gettext domain. Bug fixes
that also affect Keila are welcome upstream at
https://github.com/pentacent/keila as well.

## Development setup

The setup is the same as for Keila. See
[docs/development.md](docs/development.md).

## Zones and Keila files

EventLetter takes over Keila's security fixes and merges or cherry-picks
Keila releases on purpose, once a month. The rules are in
[ADR 0018](docs/adr/0018-soft-fork-with-zones.md) and, for new features,
[ADR 0008](docs/adr/0008-keep-the-fork-easy-to-update.md): own modules and
tables, strings in our own Gettext domain, and every touched Keila file listed
in [docs/upstream.md](docs/upstream.md). Marked small hooks (comment
`Eventletter:`) remain the rule for the red zone.

## Translations

Translation files are in `priv/gettext/<locale>/LC_MESSAGES`.
EventLetter maintains English, German, French and Luxembourgish. Other
languages from Keila are kept but may miss strings for new features.

After adding a text, run `mix gettext.extract` to update the templates in
`priv/gettext`, and add the translations. CI fails if a text of the code is
missing from a template (`mix eventletter.gettext.check`), and a test fails if
a text of a template has no German, French or Luxembourgish translation.

Use the `gettext` macros with a literal text; a call to the `Gettext` module
is not seen by the extraction. `cloud.pot` holds the texts of the hosted
variant, which the extraction without `KEILA_CLOUD` does not see either: do
not commit a shrunk `cloud.pot` (`git checkout priv/gettext/cloud.pot`).

In Luxembourgish (`lb`), address readers with the polite form and use the
official spelling, as spellchecker.lu checks it: for example "Dir", "Iech" and
"Mir", and "wgl." for "please".

Help with translations is welcome. Open tasks are listed under
[good first issue](https://github.com/TS-LU/eventletter/labels/good%20first%20issue).

## License of contributions

By submitting a contribution, you agree that it is licensed under the
GNU Affero General Public License v3.0 or later, like the rest of the project.

## Code of conduct

Everyone taking part in this project follows the
[Code of Conduct](CODE_OF_CONDUCT.md).
