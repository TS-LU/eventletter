# Roadmap

Where Eventletter stands and what comes next. Versions are targets, not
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

## Next

Nothing is fixed for the next release yet. Ideas and wishes are welcome as Discussions on GitHub.

## Later

| Version | Content |
|---|---|
| 0.4.0 | Open registration with email confirmation, guests, capacity and waiting list, external events and meeting points |
| 0.5.0 | Event block in newsletters, calendar attachment (ICS) in emails |
| 0.6.0 | Choice polls and votes with personal links, poll block in newsletters |
| 1.0.0 | Stable data model and upgrade path, also from an existing Keila installation |

## Dependencies

- **earmark** (Markdown rendering, from Keila) is no longer maintained and
  has an open advisory (EEF-CVE-2026-48591) without a fixed version. Check
  at the next Keila merge whether Keila moves to MDEx; otherwise replace it
  in Eventletter.
- **idna** stays at 7.1.0 (EEF-CVE-2026-117678) until hackney (`~> 7.1.0`) and
  swoosh (`< 8.0.0`) allow 8.0.

## Interface languages

- Luxembourgish as a full interface language. Reply pages and event emails
  are already available in Luxembourgish.
- Further languages are welcome as contributions, see
  [CONTRIBUTING.md](../CONTRIBUTING.md).

## Nextcloud integration (planned)

Many clubs already keep their files and calendars in Nextcloud. Eventletter
should work with it instead of next to it. Planned steps, the first two first:

1. **Attachments from Nextcloud:** pick PDF files for events and campaigns
   from a Nextcloud folder (WebDAV file picker) instead of uploading them again.
2. **Events in the Nextcloud calendar:** publish the events of a project as a
   protected calendar feed (ICS) or through CalDAV, so that they appear in the
   Nextcloud calendar and on phones.
3. **Contacts and groups:** keep contacts and segments in line with Nextcloud
   address books and groups (CardDAV).
4. **Sign-in with Nextcloud:** log in to Eventletter with the Nextcloud account
   (OpenID Connect).
5. **Nextcloud app:** open Eventletter from the Nextcloud menu, first through
   the External sites app, later as a small Nextcloud app.

## Not planned

Payments, ticket shop, CRM features, mobile apps.

Ideas and requests are welcome as
[issues](https://github.com/TS-LU/eventletter/issues).
