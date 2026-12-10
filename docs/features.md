# Features and status

This page describes what Eventletter is, which features it has today and which
are planned. It is updated with every release.

Status legend: **Available** = in the current code, **In progress** = being
built for the next release, **Planned** = accepted for a later milestone,
**Idea** = possible, not decided.

## What Eventletter is

Eventletter is a self-hosted tool for clubs, associations, local groups and
other volunteer organisations. It combines two things that small organisations
usually handle with separate tools or by hand:

1. **Newsletters** to members and subscribers
2. **Events with invitations and replies**: monthly meetings, general
   assemblies, receptions, trips, external events

Organisers work in one interface, with one login and one list of contacts.
Invited people reply through a personal link in their email; they do not need
an account.

Eventletter is based on [Keila](https://github.com/pentacent/keila), an open
source newsletter tool. All newsletter features come from Keila. Eventletter
adds the events module and keeps close to Keila so that Keila's improvements
and security fixes can be taken over.

### Who it is for

- Organisations with a few organisers and tens to a few thousand contacts
- Organisers with very different IT skills: the main screens stay simple,
  advanced settings are folded away
- Organisations that want to keep member data on their own server, for example
  for data protection reasons

### What it is not

- Not a membership database or CRM: contacts are imported from the
  organisation's own member list
- Not a ticket shop: no payments
- No tracking of individual readers, no profiling

## Principles

- **One tool, one login, one contact list** for newsletters and events
- **Privacy first:** minimal data, no third-party scripts on public pages, no
  personal data in links, reply links can be revoked
- **Clear meaning of replies:** being planned for an event (opt-out) is not the
  same as accepting; declining an event is not unsubscribing from newsletters
- **Nothing is sent without a click:** recurring invitations are drafts until an
  organiser sends them
- **Multilingual:** English, German and French
- **Self-hosted with Docker**, documented for plain servers and Plesk

## Newsletters (from Keila)

| Feature | Status |
|---|---|
| Campaigns with block editor, Markdown and MJML | Available |
| Templates and styles | Available |
| Contacts with custom data, import and export (CSV) | Available |
| Segments (filtered contact groups) | Available |
| Sign-up forms with double opt-in, captcha support | Available |
| Unsubscribe links in every message | Available |
| Scheduled sending, sending limits per sender | Available |
| Senders: SMTP, Amazon SES, Sendgrid, Mailgun, Postmark | Available |
| Public campaign archive | Available |
| PDF attachments for campaigns (Eventletter, 0.2.1) | Available |
| Campaign files on the archive page, optional download (Eventletter, 0.3.0) | Available |
| Segment and number of recipients in the campaign list (Eventletter, 0.3.1) | Available |
| REST API for contacts, campaigns, segments, senders | Available |
| Interface in English, German, French and more | Available |

## Events

| Feature | Version | Status |
|---|---|---|
| Event types with default settings (for example "Monthly meeting") | 0.2.1 | Available |
| Create, edit, cancel, archive and duplicate events | 0.2.1 | Available |
| Invite contacts by segment; list shown before sending, then fixed | 0.2.1 | Available |
| Reply modes: opt-in, opt-out, explicit reply, information only | 0.2.1 | Available |
| Personal reply link without account, revocable; replies only by button click | 0.2.1 | Available |
| Invitation, update and cancellation emails through Keila's senders | 0.2.1 | Available |
| Emails with the organiser's own text, entry code, PDF attachments and an optional Keila HTML template | 0.2.1 | Available |
| Reply pages and emails in English, German, French and Luxembourgish | 0.2.1 | Available |
| Calendar file (ICS) on the reply page | 0.2.1 | Available |
| Participant overview with counts per state | 0.2.1 | Available |
| Replies entered by organisers (for example after a phone call) | 0.2.1 | Available |
| Change history (who changed which reply, when) | 0.2.1 | Available |
| CSV export of participants (instance administrators) | 0.2.1 | Available |
| Recurring events (weekly, monthly by date or weekday, yearly) | 0.3.0 | Available |
| Reply deadline and change deadline, also as days before the start | 0.3.0 | Available |
| Reminders before the event or the deadline | 0.3.0 | Available |
| Attendance list on the day, printable list | 0.3.0 | Available |
| Organiser screens fully in German and French | 0.3.1 | Available |
| Open registration with email confirmation | 0.4.0 | Planned |
| Guests (number of accompanying persons) | 0.4.0 | Planned |
| Capacity limit and waiting list | 0.4.0 | Planned |
| External events and meeting points | 0.4.0 | Planned |
| Event block in newsletters | 0.5.0 | Planned |
| REST API for event types and events (list, create, update) | next | Planned |
| New email template from an existing one, edited in a form without HTML | next | Planned |
| Calendar attachment (ICS) in emails | later | Idea |
| Protected calendar feed per organisation | later | Idea, see [Nextcloud](roadmap.md#nextcloud-integration-planned) |
| XLSX export | later | Idea |

## Date polls

Date polls are switched off by default (`POLLS_ENABLED`) until they are complete.

| Feature | Version | Status |
|---|---|---|
| Polls with up to 20 proposed dates, answers yes, if need be or no | 0.3.0 | Available behind the switch |
| Personal signed answer links, optional names, anonymous polls | 0.3.0 | Available behind the switch |
| Organiser screens: create, edit, invite segments, results, close the poll | 0.3.1 | Available behind the switch |
| Create the event from the chosen date with the same invitees | 0.3.1 | Available behind the switch |
| Invitation and reminder emails, CSV export | next | In progress |
| Choice polls and votes, poll block in newsletters | 0.6.0 | Planned |

## Interface languages

| Language | Status |
|---|---|
| English | Available |
| German, French | Available |
| Luxembourgish for reply pages and event emails | Available |
| Luxembourgish for the whole interface | Planned |
| Further languages from Keila (Spanish, Italian, Hungarian and others) | Available for Keila screens |

## Project and operations

| Feature | Status |
|---|---|
| Docker image `ghcr.io/ts-lu/eventletter` with SBOM and provenance, built on release tags | Available |
| Eventletter name and mark, "based on Keila", source code link in the footer | Available |
| Compose example with PostgreSQL, Mailpit override for test instances | Available |
| Guides: installation, configuration, Plesk, upgrading, backup, tips, troubleshooting | Available |
| Theming: logo, colours, fonts and name per instance and per project | Available |
| CI: compile, format, tests, Docker build on every pull request | Available |
| Monthly check for new Keila releases | Available |
| Nextcloud integration (files, calendar, contacts, login) | Planned, see [roadmap](roadmap.md#nextcloud-integration-planned) |
| Upgrade path from an existing Keila installation | Planned (1.0.0) |

## How decisions are made

Larger technical decisions are written down as
[architecture decision records](adr/README.md) before code is written.
The milestones are listed in the [roadmap](roadmap.md), the released changes in
the [changelog](../CHANGELOG.md). Ideas and wishes are welcome as
[issues](https://github.com/TS-LU/eventletter/issues).
