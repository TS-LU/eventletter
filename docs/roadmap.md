# Roadmap

Where EventLetter stands and what comes next. Versions are targets, not
promises. The status of every single feature is in [features.md](features.md),
the released changes are in the [changelog](../CHANGELOG.md).

## Released

| Version | Content |
|---|---|
| 0.2.1 | Events: types, invitations by segment, reply modes, personal reply links, emails with own text, attachments and templates, participant overview, change history, CSV export. PDF attachments for campaigns. Docker image and release workflow |
| 0.3.0 | Recurring events, reply deadlines, reminders, attendance list, theming per instance and project, campaign files on the archive page |
| 0.3.1 | Complete German and French interface, date polls for organisers (behind the `POLLS_ENABLED` switch), segment and recipients in the campaign list, new default logo, sign-in fixes |
| 0.3.2 | Campaign and event templates, layouts without HTML, templates from existing drafts, sending a campaign to more recipients, copying a campaign through the API, previews, test emails and a send check for event emails, group messages to participants, easier date polls (answer page, results grid, answers by organisers, reminders, fixing the date with a calendar email), date poll emails, README and feature list |
| 0.3.3 | Creating a date poll on one page with a series helper, preview, test email and send check, using a poll as a new poll, poll cards with closing time and best date, a changed date tells the invitees again, security updates of JavaScript packages, contributions to the public repository are taken over into the next release |
| 0.3.4 | REST API for event types and events: list, show, create and update through the project API key ([ADR 0012](adr/0012-events-api.md), [api.md](api.md)) |
| 0.3.5 | Two-factor sign-in with an authenticator app and recovery codes, optional per user, setting `TWO_FACTOR` and an operator reset; security updates of Phoenix, Plug, LiveView, Ecto and further packages ([ADR 0013](adr/0013-two-factor-sign-in.md)) |
| 0.3.6 | Fixes from a security review: sign-in and two-factor sign-in, public reply pages, API and date polls; menu and project overview in four groups |
| 0.3.7 | Email delivery visible per participant (status of the latest email, marking by hand, filter, a message id header in every email), connection check for SMTP senders, event page in tabs with one main action per state, cleaner footer, event list with filters and an agenda by month, trash with restore for 30 days for contacts, campaigns, event drafts and date poll drafts ([ADR 0015](adr/0015-trash.md)) |
| 0.3.8 | Dossiers (collections of campaigns) with a filter in the campaign list, statistics per dossier, per project and, for administrators, across all projects; administrators can remove the second factor of a user who lost the phone; a brake for wrong passwords with an email to the owner of the account; a "What's new" window once per version ([ADR 0013](adr/0013-two-factor-sign-in.md), [ADR 0016](adr/0016-campaign-groups.md)) |

## Next

Built or being built, not released yet. The order is the planned order.

| Version | Content |
|---|---|
| 0.3.9 | Visual email editor: drag and drop with club blocks in the colours, fonts and logo of the theme, locked header and footer, MJML code only for administrators; fill-in mode for phones with a form, photo upload, phone preview and test email ([ADR 0017](adr/0017-visual-email-editor.md)); in German and French the interface says "Groups" instead of "Segments" (translation only); new menu for phone, tablet and computer: groups in the side bar that open and close, a tile overview as the start page of the project, a narrow icon bar on a tablet in portrait, footer links under "Account and info"; sessions extended while they are used, with "Stay signed in on this device" at sign-in |
| 0.3.10 | Passkeys (WebAuthn) as a second factor next to the authenticator app; page "Backups" (last run and status, read-only) and a project export as a ZIP file; project settings in tabs that work on a phone (general, sending with default sender, reply address, layout and language of new contacts, appointments and polls with time zone, reply deadline and reminders as defaults), stored in an own table; public demo instance that resets itself every three hours (`DEMO_MODE`: fixed demo login, locked account and sender settings, no email is sent at all), with a seed of invented club data and a guide to run it yourself |
| 0.3.11 | Assistants (step by step, for beginners, on phone, tablet and computer) for new campaigns and new events: template or layout, recipients, content (link to the editor), check and send; event type, date and place, invitation and reply mode, check. A progress bar, back at any time, the draft is saved after each step, defaults from the project settings, and "All options" opens the existing form of the same draft. The assistant for date polls follows with 0.4.0 |
| 0.3.12 | Dossiers with events and date polls next to campaigns: a timeline of all emails and dates of a topic, tabs per kind; more statistics: clicks per link, opens and clicks over seven days, reply and attendance rates of events, participation in date polls, comparison per dossier. Only sums and rates, no profiles of single people; project settings tab "Texts": signature and footer for the whole project |
| 0.3.13 | Archive as PDF for a campaign, an event, a date poll or a whole dossier: content, what was sent when and to how many people, replies and results, change history, attached PDF files page by page and the original email inside the PDF. A list of recipients only when chosen. The same data and the statistics also as CSV and XLSX. Exports are numbers only by default; lists of people only where the instance and the project allow it, after a warning, with a purpose and a log; project settings tab "Data": days in the trash and the level of exports, never looser than the instance allows |
| 0.3.14 | Roles per project: responsible (everything, also sending), editing (drafts, preview, test email, no sending), helpers (participant lists, attendance) and read-only (statistics, archive); without a role nothing changes |

Ideas and wishes are welcome as Discussions on GitHub.

## Code check and after

The versions up to 0.4.x above are built first. After that, independent
reviewers check the public code: security, correctness, tests, accessibility on
phones and tablets, and the upgrade path. They get the public repository only,
without secrets, server names or personal data (the same snapshot check as for
every release). Findings are fixed before new features start.

Features that are discussed from 11 December 2026 on are collected here and
built after the code check, not added to the versions above.

| Version | Content |
|---|---|
| Not scheduled | Simple placeholders for emails: names without code, adapted to the language, for example `%Vorname%`, `%Name%`, `%E-Mail%` in German and `%Prénom%`, `%Nom%`, `%E-mail%` in French (English and Luxembourgish in the same way). All variants point to the same Liquid fields (`{{ contact.first_name }}` and so on) and can have a fallback value. Buttons "Insert placeholder" in the visual editor, in the fill-in mode and in the subject line, labelled in the language of the interface |

## Later

| Version | Content |
|---|---|
| Not scheduled | Reading returned emails (bounces) from a mailbox through IMAP and matching them to the participant, with a hint where the mail server reports a delivery |
| Not scheduled | Automatic export of archive PDFs to Nextcloud (new files only) |
| Not scheduled | Device groups of opens and clicks (phone, computer, privacy proxy) as sums, without storing the user agent |
| Not scheduled | Sign-in with a passkey alone, without a password |
| Not scheduled | Change history for date polls, like the one of events (for example for marks that an email did not arrive) |
| Not scheduled | Date polls: progress on phones ("3 of 8 answered"), result page that explains the recommended date, a calendar-style grid to pick dates |
| Not scheduled | Event form in sections, event template library, search across events, polls and campaigns |
| Not scheduled | Luxembourgish for the whole interface, step by step: sign-in and account first, then events and polls |
| Not scheduled | Documentation site generated from the `docs` folder; public demo instance with invented data |
| Not scheduled | Dates in the French interface: Keila's local time element follows the browser language instead of the interface language, so a French screen can show a German date |
| 0.4.0 | Polls beyond dates, as simple as common poll tools: choice polls with text or image options, single or multiple choice, yes/no/abstain votes (as an opinion poll unless the statutes allow online votes), a limit per option, results hidden until closing; helper lists with tasks or shifts and places, sign-up and sign-off by personal link, reminder the day before. Creation in three steps with templates, answer pages made for phones |
| 0.4.1 | Open registration with email confirmation, places per event, guests, waiting list with automatic move-up, external events and meeting points |
| 0.5.0 | Event block in newsletters, calendar attachment (ICS) in emails |
| 0.6.0 | Poll block in newsletters |
| 1.0.0 | Stable data model and upgrade path, also from an existing Keila installation |

## Dependencies and upkeep

- A **Keila day** and a **maintenance day** once a month: read Keila's
  changelog and decide per release (merge, cherry-pick or skip, noted in
  `docs/upstream-log.md`); `mix hex.audit`,
  `mix hex.outdated` and `npm audit`, rebuild the image on the current Elixir
  and Erlang base, patch release when something relevant to security changed
  (ADR 0018).
- **earmark** (Markdown rendering, from Keila) is no longer maintained and
  has an open advisory (EEF-CVE-2026-48591) without a fixed version. EventLetter
  replaces it with MDEx, without waiting for Keila.
- **idna** stays at 7.1.0 (EEF-CVE-2026-117678) until hackney (`~> 7.1.0`) and
  swoosh (`< 8.0.0`) allow 8.0.

## Interface languages

- Luxembourgish as a full interface language, step by step. Reply pages and
  event emails are already available in Luxembourgish.
- Further languages are welcome as contributions, see
  [CONTRIBUTING.md](../CONTRIBUTING.md).

## Nextcloud integration (planned)

Postponed: the items above come first.

Many clubs already keep their files and calendars in Nextcloud. EventLetter
should work with it instead of next to it. Planned steps, the first two first:

1. **Attachments from Nextcloud:** pick PDF files for events and campaigns
   from a Nextcloud folder (WebDAV file picker) instead of uploading them again.
2. **Events in the Nextcloud calendar:** publish the events of a project as a
   protected calendar feed (ICS) or through CalDAV, so that they appear in the
   Nextcloud calendar and on phones.
3. **Contacts and groups:** keep contacts and segments in line with Nextcloud
   address books and groups (CardDAV).
4. **Sign-in with Nextcloud:** log in to EventLetter with the Nextcloud account
   (OpenID Connect).
5. **Nextcloud app:** open EventLetter from the Nextcloud menu, first through
   the External sites app, later as a small Nextcloud app.

## Not planned

Payments, ticket shop, CRM features, mobile apps.

Ideas and requests are welcome as
[issues](https://github.com/TS-LU/eventletter/issues).
