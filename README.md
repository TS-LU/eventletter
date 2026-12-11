<p align="center">
  <img src="docs/images/logo.svg" alt="" width="96" height="96">
</p>

<h1 align="center">Eventletter</h1>

<p align="center">
  <a href="https://github.com/TS-LU/eventletter/releases/latest"><img src="https://img.shields.io/github/v/release/TS-LU/eventletter" alt="Latest release"></a>
  <a href="LICENSE.md"><img src="https://img.shields.io/github/license/TS-LU/eventletter" alt="License: AGPL-3.0"></a>
  <a href="https://github.com/TS-LU/eventletter/pkgs/container/eventletter"><img src="https://img.shields.io/badge/image-ghcr.io%2Fts--lu%2Feventletter-blue?logo=docker&logoColor=white" alt="Container image on ghcr.io"></a>
</p>

<p align="center">
  <strong>Invite members, collect replies, find dates and send the newsletter, in one self-hosted tool for clubs and associations.</strong>
</p>

Eventletter is made for volunteer organisations: monthly meetings, general
assemblies, trips and the club newsletter, with one contact list and one
login. Members reply through a personal link in their email and never need an
account. Everything runs on your own server.

**Deutsch:** Eventletter verschickt Einladungen, sammelt Zusagen, findet
Termine und versendet den Newsletter für Vereine. Die Oberfläche gibt es auf
Deutsch, die Seiten für Mitglieder auch auf Luxemburgisch. Die Anleitungen in
[docs](docs/README.md) sind auf Englisch.

**Français :** Eventletter envoie les invitations, recueille les réponses,
trouve des dates et envoie la newsletter des associations. L’interface existe
en français, les pages pour les membres aussi en luxembourgeois. Les guides
dans [docs](docs/README.md) sont en anglais.

> **Status:** in active use by a club, version 0.3. The data model can still
> change before 1.0; upgrades are migrated automatically. See the
> [changelog](CHANGELOG.md) and the [roadmap](docs/roadmap.md).

## What Eventletter adds to Keila

Keila is a newsletter tool: write a campaign, choose a segment, send it.
A club needs more than that. It invites members to meetings and wants to
know who comes, looks for a date that suits most people, and sends the
same kinds of emails every month. Eventletter adds exactly this, on top of
Keila's newsletter features.

| | Keila | Eventletter |
|---|:---:|:---:|
| Newsletters: campaign editors, email templates, contacts, segments, sign-up forms, senders, scheduling, archive, REST API | ✓ | ✓ |
| [Events with replies](#events-with-replies), reminders, entry code and attendance list | – | ✓ |
| [Date polls](#date-polls) with personal links and a results grid | – | ✓ |
| [Campaign and event templates](#campaign-and-event-templates) | – | ✓ |
| [Layouts without HTML](#layouts-without-html) | – | ✓ |
| [PDF attachments](#pdf-attachments) for campaigns and events | – | ✓ |
| [Preview, test email and check before sending](#preview-test-email-and-check-before-sending) for event emails | – | ✓ |
| [Send to more recipients](#send-to-more-recipients) after a campaign went out | – | ✓ |
| Segment and number of recipients in the campaign list | – | ✓ |
| [Copy a campaign through the API](#copy-a-campaign-through-the-api) | – | ✓ |
| [Create and update events through the API](#create-and-update-events-through-the-api) | – | ✓ |
| [All screens in German and French, public pages also in Luxembourgish](#languages) (Keila: its own screens only, no Luxembourgish) | partly | ✓ |
| [Logo, colours, fonts and name from the configuration](#your-own-look) | – | ✓ |

### Events with replies

**In the club:** you invite to the monthly meeting or the general assembly
by email and then count answers from replies, calls and chat messages.
Until the evening itself nobody knows how many chairs are needed.

**With Eventletter:** every member gets a personal link and replies with one
click, without an account. You see at once who comes, who does not and who
has not answered yet. Reminders go out on their own, the entry code of the
room travels with the invitation, and on the day you print the attendance
list.

![Event page with the replies of the invited members](docs/images/event.png)

| | |
|---|---|
| <img src="docs/images/reply.png" alt="Reply page on a phone" width="300"> | ![Attendance list for the day](docs/images/attendance.png) |
| Reply page on a phone | Attendance list for the day |

### Date polls

**In the club:** finding a date for the summer party means long email
chains, and in the end someone still counts the answers by hand.

**With Eventletter:** you propose a few dates, members tick yes, if need be
or no on their phone, again without an account. The best date is
highlighted in one grid. Fix it with one click: everyone gets the date with
a calendar entry, and the event is already prepared.

| | |
|---|---|
| <img src="docs/images/poll-answer.png" alt="Answer page of a date poll on a phone" width="300"> | ![Results grid of a date poll](docs/images/poll-results.png) |
| Answer page on a phone | Results grid for organisers |

### Campaign and event templates

**In the club:** the same emails come back every year: the monthly
newsletter, the invitation to the general assembly with its agenda. Each
time someone searches last year's email and copies it by hand.

**With Eventletter:** keep these emails as templates, with their PDF files.
A new campaign starts from a template with one click, and a meeting template
only asks for the date.

![Campaign and event templates](docs/images/templates.png)

### Layouts without HTML

**In the club:** the board changes every few years, and the new secretary
cannot change the email design because it is written in HTML.

**With Eventletter:** header, logo and signature are set in a simple form
with a live preview. No HTML needed.

![New layout without HTML](docs/images/layout.png)

### PDF attachments

**In the club:** the agenda, the minutes or the registration form have to be
sent separately or put somewhere online.

**With Eventletter:** attach the PDF files to the campaign or the invitation.
They can also be shown in the online archive, and you can always see which
files an email was sent with.

![Campaign with PDF attachments](docs/images/attachments.png)

### Preview, test email and check before sending

**In the club:** a typo or a wrong date in an invitation reaches every
member, and a correction email follows.

**With Eventletter:** you see the invitation as on a computer and as on a
phone, send it to yourself first, and a check tells you how many people get
it and what looks wrong, such as a missing sender or a date in the past.
Mistakes are found before the whole club sees them.

![Email preview with test email](docs/images/email-preview.png)

### Send to more recipients

**In the club:** new members join a week after the newsletter went out, and
they miss it.

**With Eventletter:** send the same newsletter to them later with one click.
Nobody gets it twice.

![Send a campaign to more recipients](docs/images/resend.png)

### Copy a campaign through the API

**In the club:** a welcome email for each new member is written again and
again.

**With Eventletter:** the membership tool can copy an existing campaign with
its files and send it to the new member on its own.

### Create and update events through the API

**In the club:** meeting dates are kept in a spreadsheet or a membership tool
and typed in a second time for the invitations.

**With Eventletter:** the other tool creates the events and keeps them up to
date through the REST API. They arrive as drafts, nothing is sent: the
organiser checks and sends in the web interface. Guide: [docs/api.md](docs/api.md).

### Two-factor sign-in

**In the club:** board members reuse passwords, and whoever knows one can
read the member list and write to every member.

**With Eventletter:** each user can turn on a code from an authenticator app
as a second step after the password, with recovery codes for a lost phone.
Guide: [docs/two-factor.md](docs/two-factor.md).

### Languages

**In the club:** members speak Luxembourgish, German or French, and not all
board members are at ease with English screens.

**With Eventletter:** every screen is in English, German and French. The
pages and emails members see are also in Luxembourgish.

### Your own look

**In the club:** emails and pages from an outside tool look foreign, and
members do not recognise their club.

**With Eventletter:** logo, colour, fonts and name are your club's, in the
menu, on the reply pages and in the emails.

![Theme settings with preview](docs/images/theme.png)

The full list with the status and the technical details of every feature is
in [docs/features.md](docs/features.md). All screenshots come from a demo
instance with invented data.

## Quick start

Eventletter runs as a Docker container next to PostgreSQL:

```sh
mkdir eventletter && cd eventletter
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/compose.yaml
curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/.env.example -o .env
# fill in .env, then:
docker compose up -d
```

Then put a reverse proxy with TLS in front of it. The step-by-step guide is in
[docs/installation.md](docs/installation.md).

## Documentation

| For | Read |
|---|---|
| Administrators | [Installation](docs/installation.md) · [Configuration](docs/configuration.md) · [Upgrading](docs/upgrading.md) · [Backup](docs/backup.md) · [Troubleshooting](docs/troubleshooting.md) |
| Organisers | [Tips](docs/tips.md) · [Events](docs/events.md) · [Date polls](docs/polls.md) · [Templates](docs/content-templates.md) · [Campaign attachments](docs/campaign-attachments.md) · [Send to more recipients](docs/campaign-resend.md) · [REST API](docs/api.md) · [Two-factor sign-in](docs/two-factor.md) · [Trash](docs/trash.md) · [Dossiers](docs/dossiers.md) · [Theming](docs/theming.md) · [Newsletter editor (Keila docs)](https://www.keila.io/docs/) |
| Contributors | [Contributing](CONTRIBUTING.md) · [Development setup](docs/development.md) · [Architecture decisions](docs/adr/README.md) · [Working with upstream Keila](docs/upstream.md) |
| Everyone | [Features](docs/features.md) · [Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) |

The complete index is in [docs/README.md](docs/README.md).

## Contributing

Bug reports, ideas and pull requests are welcome. Please read
[CONTRIBUTING.md](CONTRIBUTING.md) first. Security issues go through
[SECURITY.md](SECURITY.md), not through public issues.

## Author

Eventletter is written and maintained by
[Tom Schockmel](https://github.com/TS-LU).

## Based on Keila

Eventletter is built on [Keila](https://github.com/pentacent/keila), the open
source newsletter tool by Pentacent. Campaigns, contacts, segments, sign-up
forms and sending come from Keila, and Eventletter keeps close to it so that
Keila's improvements and security fixes can be taken over. Thanks to the
Keila authors for their work. How the two code bases are kept together is
described in [docs/upstream.md](docs/upstream.md).

## License

Eventletter is free software under the
[GNU Affero General Public License v3.0 or later](LICENSE.md).
See [NOTICE.md](NOTICE.md) for the origin of the code and what is not
covered by the license.
