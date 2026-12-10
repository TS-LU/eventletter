# Changelog

All notable changes to Eventletter are listed in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
Eventletter is maintained by [Tom Schockmel](https://github.com/TS-LU).
Each release names the Keila version it is based on. Upstream changes are listed in
[CHANGELOG.keila.md](CHANGELOG.keila.md).

## [Unreleased]

## [0.3.1] - 2026-12-10

Based on Keila 0.40.2.

### Added

- Switch `POLLS_ENABLED` for date polls, off by default: without it, the
  menu entry is hidden and all poll pages answer "not found"
- Date polls, screens for organisers: list, create and edit polls with their
  dates, add invitees from segments, see the results per date and per person,
  close the poll with the chosen date and create a draft event from it with
  the same invitees
- The campaign list shows under each subject who the campaign goes to: the
  segment (or "All contacts") and the number of recipients, counted from the
  sent messages or, before sending, from the active contacts of the segment.
  Only organisers see it
- Documentation for the public repository: README with feature overview and
  screenshots from a demo instance, complete list of configuration
  variables, tips for organisers, troubleshooting guide, extended roadmap
  with the planned Nextcloud integration, updated feature status

### Changed

- New default logo: the Eventletter mark, a tile with an envelope flap and two
  agenda lines, also as favicon. Without a theme, the name is followed by
  "based on Keila", and public pages end with a small brand line
- The Compose example passes `POLLS_ENABLED`, and `.env.example` names the
  current version
- The email field placeholder is "name@example.org"; the field names on the
  sign-in page are translatable (German, French)
- The interface for events, event types, series, attendance, theme and
  campaign files is fully translated into German and French. Its texts moved
  from Keila's default Gettext domain into the own `eventletter` domain. The
  change history of an event is shown in the interface language

### Fixed

- Theme fonts were not applied: the `@font-face` rules were written into the
  page as text instead of CSS
- Wide theme logos were squeezed into a small square. They now keep their
  proportions. In the side menu and on the sign-in page a set logo is shown
  large and replaces the name, so the name no longer appears twice
- The sign-in page no longer links to sign-up when registration is disabled

## [0.3.0] - 2026-12-10

Based on Keila 0.40.2.

### Added

- Event reminders (ADR 0006): rules with a number of hours before the start or
  before the reply deadline, optionally only for people without a reply. Rules
  of an event type are copied into new and duplicated events and can be
  switched off per event. A job checks them every 15 minutes and sends each
  reminder once per rule and person
- Reply and change deadlines can be entered as days before the start; the
  event page shows both deadlines
- Theming (ADR 0004): logo, accent colours, fonts and display name per
  project under "Theme" with live preview and contrast check, instance
  defaults through `THEME_*` environment variables, applied to the admin
  interface and public pages
- Event emails with a template take their colours from the template assigns
  `event_accent_color`, `event_link_color`, `event_button_color` and
  `event_button_text_color`
- Recurring events (ADR 0006): weekly, monthly by day, monthly by n-th or
  last weekday and yearly series with an end date or count. Dates are created
  as drafts up to a horizon by a daily job and keep their local time across
  daylight saving time; nothing is sent without a click. Single dates can be
  skipped, and changes of one date can be applied to the following ones.
  New dates copy the reminder rules of the series template
- Attendance list (ADR 0006): mark invited people as present, absent or
  excused with one tap, search by name and print a list for the day.
  Attendance is separate from the reply, recorded in the change history and
  included in the CSV export
- The public archive page of a campaign lists its files with name and size.
  The new campaign setting "Make attachments downloadable in the archive"
  (off by default) makes them downloadable through links with an unguessable
  token (ADR 0005, amendment)
- Date polls, first part (ADR 0007): polls with up to 20 proposed dates,
  answers yes, if need be or no per date, personal signed answer links with
  an answer page, totals and best dates for participants, optional names and
  anonymous polls. Screens for organisers, emails and export follow

### Changed

- Luxembourgish texts of event emails and reply pages use "Däer", "Äech",
  "mir" and "wgl."; the rule is in the contributing guide

### Fixed

- Sending a test email no longer crashes the campaign editor when the mail
  server refuses it, for example because the login failed. The editor shows a
  readable message instead. The same bug exists in Keila.

## [0.2.1] - 2026-12-10

Based on Keila 0.40.2.

### Added

- Footer link to the source code of the running instance (AGPL-3.0 section 13),
  configurable with `SOURCE_CODE_URL`
- Release workflow that publishes the image `ghcr.io/ts-lu/eventletter` with
  SBOM and provenance and creates the GitHub release

- Project documentation: README, notice, contributing guide, security policy,
  code of conduct, documentation index and architecture decision records
- ADR 0002: design of the events module
- Issue and pull request templates
- Project description with feature status (`docs/features.md`)
- Continuous integration for tests and formatting
- Mailpit override (`deploy/compose.mailpit.yaml`) for test instances
- Plesk reverse proxy guide and `MAILER_SMTP_AUTH_METHOD` in the Compose example
- Docker Compose development environment in `dev/` with PostgreSQL and a
  Mailpit email sink
- Events module (first part of 0.2.0, see ADR 0002): event types, events with
  reply modes opt-in, opt-out, explicit and information only, invitations by
  segment, personal reply links without an account, invitation, update and
  cancellation emails, reply page with calendar file, participant overview,
  change history and CSV export
- Event emails in HTML with the organiser's own invitation text, highlighted
  date and time, an optional entry code and PDF attachments (ADR 0003)
- Event emails and reply pages in English, German, French and Luxembourgish
- Event types and events can use a Keila HTML template: the email is split
  into the slots `main`, `infos`, `dagesuerdnung` and `schluss`, and the
  template gets `{{ signatur }}` and `{{ unsubscribe_link }}`
- Files of event emails are recorded per message in `message_attachments`
  (ADR 0003); a file deleted before sending fails the message
- The entry code can be left out of the emails and is no longer shown on the
  reply page once the event has ended
- PDF attachments for campaigns (0.2.1, ADR 0005): up to 5 files and 10 MB
  per campaign, added in the campaign editor, sent as email attachments and
  with test emails, copied with the campaign and fixed once sending starts

### Changed

- Product name in page titles, menu, footer, error pages and system email sender
  is now "Eventletter"; the footer credits Keila
- Replaced the Keila logo, favicon and social preview image with a placeholder
  Eventletter mark
- Version numbering restarts at 0.1.0 for Eventletter
- Update checks are always off, because they compare against Keila releases

### Removed

- Upstream CI and release workflows that publish to upstream registries
- The `extra/` directory and the Keila logo files in `.github/assets`, which are
  not covered by the AGPL
- Upstream funding file, contributor licence agreement (`.cla/`) and Keila Cloud
  tests (`test/extra/`)

### Security

- The reply pages count their rate limit per participant and against a
  global limit instead of per IP address, which behind a reverse proxy was
  the same for every visitor

[Unreleased]: https://github.com/TS-LU/eventletter/compare/v0.3.1...main
[0.3.1]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.1
[0.3.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.0
[0.2.1]: https://github.com/TS-LU/eventletter/releases/tag/v0.2.1
