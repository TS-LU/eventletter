# Roadmap

Where EventLetter stands and what comes next. Versions are targets, not
promises. The status of every single feature is in [features.md](features.md),
the released changes are in the [changelog](../CHANGELOG.md).

[See the public project board](https://github.com/users/TS-LU/projects/2/views/1) for the status of selected issues.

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
| 0.3.9 | Visual email editor: drag and drop with club blocks in the colours, fonts and logo of the theme, locked footer, MJML code for every user; fill-in mode for phones with a form, photo upload, phone preview and test email ([ADR 0017](adr/0017-visual-email-editor.md)); in German and French the interface says "Groups" instead of "Segments" (translation only); new menu for phone, tablet and computer: groups in the side bar that open and close, a tile overview as the start page of the project, a narrow icon bar on a tablet in portrait, footer links under "Account and info"; sessions extended while they are used, with "Stay signed in on this device" at sign-in |
| 0.3.10 | Passkeys (WebAuthn) as a second factor next to the authenticator app ([ADR 0014](adr/0014-passkeys.md)); settings of a project in tabs with "Texts", "Sending" (default sender and layout) and "Appointments and polls" (time zone and language) ([ADR 0019](adr/0019-project-settings.md)); page "Backups" (last run and status, read-only) and a project export as a ZIP file ([ADR 0020](adr/0020-backups-and-project-export.md)); demo mode with locked pages and no email delivery, invented club data and a guide to run a demo that resets itself ([ADR 0021](adr/0021-demo-instance.md)) |
| 0.3.11 | Assistants for beginners for a new email (start, recipients and sender, content in the editor, check) and a new event (what and when, replies, invitation, check), on phone, tablet and computer; the draft is saved after each step and can be opened in the full forms ([ADR 0022](adr/0022-assistants.md)). The assistant for date polls follows with 0.4.0 |
| 0.3.12 | Dossiers with events and date polls next to campaigns: a timeline of all emails and dates of a topic, tabs per kind; more statistics: clicks per link, opens and clicks over seven days, reply and attendance rates of events, participation in date polls, comparison per dossier. Only sums and rates, no profiles of single people; project settings tab "Texts": signature and footer for the whole project |
| 0.3.13 | Tagged without an image and without a release, because the release workflow did not start. Its content is in 0.3.14 |
| 0.3.14 | New look with calmer dark colours and a light appearance, following the device or a choice per device; new side bar and menu, a start page of the project built around tasks (next event, main actions, recent activity), the projects as cards, a clearer event page and dossiers as links in the campaign list, on phone, tablet and computer. Administrators are told about newer releases of EventLetter; the server asks GitHub once a day, and the check can be turned off |
| 0.3.15 | Phones: the open menu takes the whole screen, and the "New" button of the start page no longer covers the last entry |
| 0.3.16 | Archive as PDF for an email, an event, a date poll or a whole dossier: content, what was sent when and to how many people, replies and results, change history, attached PDF files page by page and the original email inside the PDF, without names of recipients. The same data and the statistics also as CSV and XLSX. Exports are numbers only by default; lists of people only where the instance and the project allow it, after a warning, with a purpose and a log; project settings tab "Data": days in the trash and the level of exports, never looser than the instance allows |
| 0.3.17 | Markdown is rendered with MDEx instead of Earmark, which has an open security advisory and is no longer maintained; Keila is named in one place of the interface, the page "Licence and notices"; neutral starting texts |
| 0.3.18 | Roles per project: responsible (everything, also sending), editing (drafts, preview, test email, no sending), helpers (participant lists, attendance) and read-only (statistics, archive); without a role nothing changes |
| 0.4.0 | Polls beyond dates, as simple as common poll tools: choice polls with single or multiple choice, yes/no/abstain votes (as an opinion poll unless the statutes allow online votes), a limit per option, results hidden until closing; helper lists with tasks or shifts and places, sign-up and sign-off by personal link, reminder the day before. Creation in three steps, answer pages made for phones. Images as options and a week calendar come later |
| 0.4.1 | Open registration with email confirmation, places per event, guests, waiting list with automatic move-up, external events and meeting points, privacy by default, notes before the start for the first administrator and optional terms of use of the operator |
| 0.4.2 | Security fix for the permission check in the editors, and no more false warning about a missing attachment before sending |
| 0.4.3 | Fixes from the code check: security, roles, backups and recipient checks; new API keys only read unless more is chosen and expire; unsubscribing needs a click; opens and clicks are no longer measured |
| 0.4.4 | Clicks per link can be counted without knowing who clicked, off unless chosen; remarks in polls are removed with the contact; the timed jobs of an instance can be shifted |
| 0.4.5 | Who opened or clicked is removed after a set time; refused emails are tried again; for those who run their own instance: keys of the instance, health checks, state and numbers, stop sending and a maintenance mode |
| 0.4.6 | Fixes from the code check: no recipient data in summaries and logs, correct numbers in reports and lists, and much less data read for long lists and exports |
| 0.5.0 | The checked state after several rounds of fixes in sending, events, polls, campaigns, forms and the interface on phone, tablet and computer; no new features |
| 0.5.2 | Fix for the logo in dark mode: a logo with dark parts sits on a panel in the colour of the page instead of a white box |
| 0.5.3 | The logo stands directly in the header in dark mode, an instance can set a second logo for dark mode, and browsers that send only a regional language code such as `de-DE` get the base language |
| 0.5.4 | New sign-in pages: a brand panel with the logo of the instance and a compact form, a button to show the password, and a switch between automatic, dark and light appearance |
| 0.5.5 | Fix for the sign-in pages on phones: tinted header with the logo on a tile, form card that overlaps the header, larger fields and buttons for touch |
| 0.5.6 | Phone sign-in pages: the logo stands directly on the tinted header without a tile, and the header and the card edge use the accent colour of the instance |
| 0.5.7 | Fixes only: answers of date polls no longer run out of their buttons on narrow phones, reply pages and emails of events and polls name the time zone, a date poll counts people on the list, sent invitations and open answers separately; date fields of an event have names for screen readers, an empty contact search says so, the search is kept after editing a contact, a lost file choice of the CSV import is announced, and a contact group without a rule now says that it contains all contacts |
| 0.5.8 | Privacy release for anonymous polls: the stored answers can no longer be matched to people through time, order or the stored emails, counts appear only after closing and from three answers per option, anonymous polls take no limit of places, and personal event links are no longer written to the request log |
| 0.6.0 | Date polls and events: a link to the online meeting in the emails, on the reply and answer pages and in the calendar file; "if need be" can be switched off per date poll; an email to the people responsible about new answers, at most once an hour; progress while answering ("3 of 8 dates answered") and why a date is the best |
| 0.7.0 | Date polls that everybody with the link can answer without being in the contacts, and a comparison with one's own calendar when answering; events and polls inserted into newsletters, simple placeholders, an overview before sending and a calendar file in the emails of an event; a short text for each reply mode, the event form in sections, check-in on the day of an event; sign-in with a passkey alone, recovery codes as a PDF download, search across events, polls and campaigns, download of the encrypted backup; change history of polls, deleting closed polls and a period after which their answers are deleted; the whole interface in Luxembourgish, except for the visual email editor |
| 0.8.0 | Installation on Proxmox VE with one command and guides for Synology and QNAP NAS; addresses with a random key for new public pages, a limit for public form submissions, further addresses for the interface, a setting for instances run for somebody else, and Luxembourgish for browsers that ask for it |
| 0.9.0 | Returned emails (bounces) read from a mailbox through IMAP and marked, off unless configured |
| 0.10.0 | Read access for AI assistants through MCP, after signing in (OAuth) or with an API key, with the rights of the signed-in person; names and answers only where the operator and the project switch them on; off unless configured |
| 0.11.0 | Up to five own questions per event, on the reply page and at the open registration, with optional names of the guests; health questions only with explicit consent; the image also for 64-bit ARM |

Ideas and wishes are welcome as Discussions on GitHub.

## Code check and after

After 0.4.1 no new features were added until 0.6.0. Independent reviewers
check the public code: security, correctness, tests, accessibility on
phones and tablets, and the upgrade path. They get the public repository only,
without secrets, server names or personal data (the same snapshot check as for
every release). Findings are fixed before new features start.

Features that are discussed from 11 December 2026 on are collected here and
built after the code check, not added to the versions above. The order is the
planned order; each version stays small enough to release on its own.

| Version | Content |
|---|---|
| 0.12.0 | A calendar feed per project to subscribe to on phone and computer, off unless switched on; a calendar file with the shifts of a helper; twelve ready-made newsletter templates in the colours and with the logo of the project, chosen with pictures by occasion and with a phone preview; a template builder in the browser: choose occasion, colours and logo, put the blocks together by drag and drop and save the result as a template; more blocks in the visual editor (image with text, two columns, programme, quote, contact box, row of images, notice, divider), also in Luxembourgish; own sections to use again, and templates passed on between projects as a file |
| 0.13.0 | Contact import that recognises the columns of a file in English, German, French and Luxembourgish and shows them before it starts; people who unsubscribed elsewhere stay unsubscribed; a check of the sender domain (SPF, DKIM, DMARC) with hints; unsaved newsletters are kept and can be restored |
| 0.14.0 | Several people with one email address, each with an own reply to an event; people without an email address, whose replies the organisers enter |
| 0.15.0 | Helper lists: a note on overlapping shifts, a waiting list per shift, and an email to find a replacement |
| 0.16.0 | Automatic emails, ready-made to switch on or put together in the browser by drag and drop from a few blocks (start, wait, email, poll, note to the organisers) in one line, each step with an optional condition: a welcome series, a thank-you after an event with an optional poll, a monthly overview of the next events as a draft, birthdays and anniversaries, and dates that run out. Off unless switched on, with a preview of who receives what and when, and never triggered by opens or clicks; recipients choose the topics they want to receive |
| 0.17.0 | Connections to other programs: signed webhooks for replies, sign-ups and unsubscribes, without names or email addresses, with a list of deliveries and a test button; participants and polls in the API with an own permission; a node for n8n; a list of released events to embed in a website |
| 1.0.0 | Stable data model and upgrade path, also from an existing Keila installation; documentation site generated from the `docs` folder |

The order can change with the feedback of users.

## Later

Not planned for a date. Frozen on purpose until the versions above are done.

| Version | Content |
|---|---|
| Not scheduled | Nextcloud integration (see the section below), including the automatic export of archive PDFs to Nextcloud (new files only) |
| Not scheduled | Anonymous installation statistics: once a day an instance sends only its version and a random installation id to a collection point of the project at eventletter.org. IP addresses are not stored. Switched on by default, the operator can switch it off with a setting. The data protection side, including the notice at installation, is reviewed before it is built |

## Administration of an instance (later)

Planned for those who run an instance, with no date and no version yet. The
order is the planned order; each step stays small enough to release on its own.

1. **Overview page:** version and updates, backup, held sending and
   maintenance, failed emails, job queues and totals, without personal data.
2. **Users:** search, filters and a page per user.
3. **Help with access:** invitation by link, password link, sending the
   activation email again, signing a user out everywhere.
4. **Administrators:** give and take away the role in the interface.
5. **Blocking accounts** and lifting the block.
6. **Log** of what administrators did.
7. **All projects:** size, members and amount of email.
8. **Delivery:** failed emails, trying again, holding sending and switching the
   maintenance mode from the interface.
9. **System check:** configuration, test email and storage.
10. **Settings of the instance:** a notice for all users, registration on or
    off, two-factor sign-in required.

## Dependencies and upkeep

- A **Keila day** and a **maintenance day** once a month: read Keila's
  changelog and decide per release (merge, cherry-pick or skip, noted in
  `docs/upstream-log.md`); `mix hex.audit`,
  `mix hex.outdated` and `npm audit`, rebuild the image on the current Elixir
  and Erlang base, patch release when something relevant to security changed
  (ADR 0018).
- After 0.5.0: the CSV import writes contacts in batches instead of row by
  row, with the same conflict rules and line numbers in error messages.
- After 0.5.0: update Alpine.js from version 2 to 3, with browser tests for the
  affected pages first, and replace `ex_rated` for the rate limits.
- After 0.5.0: the comparison of dossiers asks the database once for all
  dossiers, and the tests run the same HTML parser as production.
- After 0.5.0: retry a message after a short database error without sending
  it twice (the delivery job is not repeated on purpose today).
- After 0.5.0: the delivery job renders mails with counting links per batch
  instead of per recipient, and the PDF archive stops early at the page limit.
- After 0.5.0: exports are requested with POST and a token instead of a link
  (sign-out by link stays because of links in emails).
- After 0.5.0: a basic content security policy and referrer policy for the
  whole application, once the scripts of the interface run without
  `unsafe-eval`.
- After 0.5.0: the check for updates no longer writes a warning to the log
  about duplicate entries.
- **idna** stays at 7.1.0 (EEF-CVE-2026-117678) until hackney (`~> 7.1.0`) and
  swoosh (`< 8.0.0`) allow 8.0.

## Interface languages

- Luxembourgish in the visual email editor and its fill-in view. All other
  screens, pages and emails are available in Luxembourgish.
- Further languages are welcome as contributions, see
  [CONTRIBUTING.md](../CONTRIBUTING.md).

## Nextcloud integration (later)

Frozen, no date: the versions above come first.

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
