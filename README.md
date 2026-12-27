<p align="center">
  <img src="docs/images/logo.svg" alt="" width="96" height="96">
</p>

<h1 align="center">EventLetter</h1>

<p align="center">
  <a href="https://demo.eventletter.org"><img src="docs/images/demo-button.svg" alt="Try the live demo" width="320" height="64"></a><br>
  <sub>Login <code>demo@example.org</code>, password <code>demo-eventletter</code></sub>
</p>

<p align="center">
  <a href="https://github.com/TS-LU/eventletter/releases/latest"><img src="https://img.shields.io/github/v/release/TS-LU/eventletter" alt="Latest release"></a>
  <a href="LICENSE.md"><img src="https://img.shields.io/github/license/TS-LU/eventletter" alt="License: AGPL-3.0"></a>
  <a href="https://github.com/TS-LU/eventletter/pkgs/container/eventletter"><img src="https://img.shields.io/badge/docker%20image-ghcr.io%2Fts--lu%2Feventletter-blue?logo=docker&logoColor=white" alt="Container image on ghcr.io"></a>
</p>

<p align="center">
  <strong>Self-hosted events, date polls and newsletters for clubs, companies and teams. Open source, AGPL-3.0.</strong>
</p>

EventLetter is made for clubs and associations, and just as well for
companies and teams: regular meetings, general assemblies, trips, team events
and the newsletter, with one contact list and one login. Guests and members
reply through a personal link in their email and never need an account.
Everything runs on your own server.

**Deutsch:** EventLetter verschickt Einladungen, sammelt Zusagen, findet
Termine und versendet den Newsletter für Vereine, Firmen und Teams. Die Oberfläche gibt es auf
Deutsch und Luxemburgisch (der visuelle Editor bleibt für Luxemburgisch englisch). Die Anleitungen in
[docs](docs/README.md) sind auf Englisch.

**Français :** EventLetter envoie les invitations, recueille les réponses,
trouve des dates et envoie la newsletter des associations, des entreprises et des équipes. L’interface existe
en français et en luxembourgeois (l’éditeur visuel reste en anglais pour le luxembourgeois). Les guides
dans [docs](docs/README.md) sont en anglais.

> **Status:** in active use by a club, version 0.11. The data model can still
> change before 1.0; upgrades are migrated automatically. See the
> [changelog](CHANGELOG.md) and the [roadmap](docs/roadmap.md).

## Trailer

[![EventLetter trailer, 60 seconds](docs/images/trailer-poster.jpg)](https://eventletter.org/#video)

People and voice are artificially generated.

## Live demo

Try EventLetter in the browser, without installing anything:
**<https://demo.eventletter.org>**

| Login | Password |
|---|---|
| `demo@example.org` | `demo-eventletter` |

The demo holds invented example data only, sends no email and is reset every
three hours. Please do not enter real data.

## What EventLetter adds to Keila

Keila is a newsletter tool: write a campaign, choose a segment, send it.
A club needs more than that. It invites members to meetings and wants to
know who comes, looks for a date that suits most people, and sends the
same kinds of emails every month. EventLetter adds exactly this, on top of
Keila's newsletter features.

| | Keila | EventLetter |
|---|:---:|:---:|
| Newsletters: campaign editors, email templates, contacts, segments, sign-up forms, senders, scheduling, archive, REST API | ✓ | ✓ |
| [Interfaces for running your own instance](docs/admin-api.md): monitoring, stop sending, maintenance mode | – | ✓ |
| [Read access for AI assistants](docs/ai-assistants.md) with the role of the member, off unless switched on | – | ✓ |
| [Numbers as CSV and XLSX, an archive as PDF](docs/exports.md); lists of people only where the instance and the project allow them | – | ✓ |
| [Start page built around tasks](#a-start-page-built-around-your-tasks), light or dark | – | ✓ |
| [Events with replies](#events-with-replies), reminders, entry code and attendance list | – | ✓ |
| [Date polls](#date-polls) with personal links and a results grid | – | ✓ |
| [Open registration](docs/events.md#open-registration) with confirmation by email, limited places, guests and a waiting list | – | ✓ |
| [Campaign and event templates](#campaign-and-event-templates) | – | ✓ |
| [Layouts without HTML](#layouts-without-html) | – | ✓ |
| [PDF attachments](#pdf-attachments) for campaigns and events | – | ✓ |
| [Events and polls inserted into newsletters](#events-and-polls-in-the-newsletter), placeholders for the name | – | ✓ |
| Overview of sender, recipients and content before a newsletter is sent | – | ✓ |
| Search across events, polls and campaigns of a project | – | ✓ |
| [Two-factor sign-in and passkeys](#two-factor-sign-in-and-passkeys) | – | ✓ |
| [Preview, test email and check before sending](#preview-test-email-and-check-before-sending) for event emails | – | ✓ |
| [Send to more recipients](#send-to-more-recipients) after a campaign went out | – | ✓ |
| Segment and number of recipients in the campaign list | – | ✓ |
| [Copy a campaign through the API](#copy-a-campaign-through-the-api) | – | ✓ |
| [Create and update events through the API](#create-and-update-events-through-the-api) | – | ✓ |
| [All screens in German, French and Luxembourgish](#languages) (Keila: its own screens only, no Luxembourgish) | partly | ✓ |
| [Logo, colours, fonts and name from the configuration](#your-own-look) | – | ✓ |

### A start page built around your tasks

**The usual way:** a tool greets you with menus and tables, and you search
for what to do next.

**With EventLetter:** the start page of a project shows the next event with
its replies, the three usual tasks and what happened last. The interface is
light or dark as your device is set, until you choose yourself.

![Start page of a project with the next event, three tasks and the latest activity](docs/images/start.png)

| | |
|---|---|
| ![The same start page in the light appearance](docs/images/start-light.png) | <img src="docs/images/start-phone.png" alt="Start page on a phone" width="240"> |
| Light appearance | On a phone |

### Events with replies

**The usual way:** you invite to the monthly meeting or the general assembly
by email and then count answers from replies, calls and chat messages.
Until the evening itself nobody knows how many chairs are needed.

**With EventLetter:** every member gets a personal link and replies with one
click, without an account. You see at once who comes, who does not and who
has not answered yet. Reminders go out on their own, the entry code of the
room travels with the invitation, and every email about the event carries a
calendar file. An event can ask a
few questions of its own, for example the choice of a meal. On the day, the start page leads to the attendance list, to tick
on a phone or print.

![Event page with the replies of the invited members](docs/images/event.png)

| | |
|---|---|
| <img src="docs/images/reply.png" alt="Reply page on a phone" width="300"> | ![Attendance list for the day](docs/images/attendance.png) |
| Reply page on a phone | Attendance list for the day |

### Date polls

**The usual way:** finding a date for the summer party means long email
chains, and in the end someone still counts the answers by hand.

**With EventLetter:** you propose a few dates, members tick yes, if need be
or no on their phone, again without an account. The best date is
highlighted in one grid. Fix it with one click: everyone gets the date with
a calendar entry, and the event is already prepared. For a meeting online, the
link goes into the invitation and the calendar entry. If the people are not in
your contacts, a date poll can be open: one link to pass on, a name or
initials, and the answers are deleted after the poll ([guide](docs/polls.md#open-date-polls)). Where the operator
switches it on, members can also compare the dates with their own calendar, with
their consent and without anything of it being stored.

| | |
|---|---|
| <img src="docs/images/poll-answer.png" alt="Answer page of a date poll on a phone" width="300"> | ![Results grid of a date poll](docs/images/poll-results.png) |
| Answer page on a phone | Results grid for organisers |

### Campaign and event templates

**The usual way:** the same emails come back every year: the monthly
newsletter, the invitation to the general assembly with its agenda. Each
time someone searches last year's email and copies it by hand.

**With EventLetter:** keep these emails as templates, with their PDF files.
A new campaign starts from a template with one click, and a meeting template
only asks for the date.

![Campaign templates of a club](docs/images/templates.png)

### Layouts without HTML

**The usual way:** the board changes every few years, and the new secretary
cannot change the email design because it is written in HTML.

**With EventLetter:** header, logo and signature are set in a simple form
with a live preview. No HTML needed.

![New layout without HTML](docs/images/layout.png)

### Events and polls in the newsletter

**The usual way:** the date of the general assembly and the question about the
summer party are typed into the newsletter again, and `Dear ,` reaches those
whose first name is missing.

**With EventLetter:** **Insert an event** or **Insert a poll** adds it as
finished text, and buttons under the subject put in the first name, the full
name or the email address. If an event or poll changes afterwards, EventLetter
says so before the newsletter is sent.

### PDF attachments

**The usual way:** the agenda, the minutes or the registration form have to be
sent separately or put somewhere online.

**With EventLetter:** attach the PDF files to the campaign or the invitation.
They can also be shown in the online archive, and you can always see which
files an email was sent with.

![Campaign with PDF attachments](docs/images/attachments.png)

### Preview, test email and check before sending

**The usual way:** a typo or a wrong date in an invitation reaches every
member, and a correction email follows.

**With EventLetter:** you see the invitation as on a computer and as on a
phone, send it to yourself first, and a check tells you how many people get
it and what looks wrong, such as a missing sender or a date in the past.
Mistakes are found before the whole club sees them.

A newsletter shows an overview before it is sent or scheduled: sender,
recipients and who of the group is left out, subject, content, attachments and
time. If something shown there changes in the meantime, nothing is sent until
the changed lines have been confirmed.

![Email preview with test email](docs/images/email-preview.png)

### Send to more recipients

**The usual way:** new members join a week after the newsletter went out, and
they miss it.

**With EventLetter:** send the same newsletter to them later with one click.
Nobody gets it twice.

![Send a campaign to more recipients](docs/images/resend.png)

### Copy a campaign through the API

**The usual way:** a welcome email for each new member is written again and
again.

**With EventLetter:** the membership tool can copy an existing campaign with
its files and send it to the new member on its own.

### Create and update events through the API

**The usual way:** meeting dates are kept in a spreadsheet or a membership tool
and typed in a second time for the invitations.

**With EventLetter:** the other tool creates the events and keeps them up to
date through the REST API. They arrive as drafts, nothing is sent: the
organiser checks and sends in the web interface. Guide: [docs/api.md](docs/api.md).

### Two-factor sign-in and passkeys

**The usual way:** board members reuse passwords, and whoever knows one can
read the member list and write to every member.

**With EventLetter:** each user can turn on a second step after the password,
a code from an authenticator app or a passkey (fingerprint, face or device
PIN), with recovery codes for a lost phone that can be saved as a PDF. A
passkey that the device stores
can also sign in on its own, without email address and password. Guide:
[docs/two-factor.md](docs/two-factor.md).

### Languages

**The usual way:** members speak Luxembourgish, German or French, and not all
board members are at ease with English screens.

**With EventLetter:** every screen is in English, German, French and
Luxembourgish, and so are the pages and emails members see. Only the visual
email editor and its fill-in view stay in English for Luxembourgish, and the
notes about a new version appear in German.

### Your own look

**The usual way:** emails and pages from an outside tool look foreign, and
members do not recognise their club.

**With EventLetter:** logo, colour, fonts and name are your club's, in the
menu, on the reply pages and in the emails.

![Theme settings with preview](docs/images/theme.png)

The full list with the status and the technical details of every feature is
in [docs/features.md](docs/features.md). All screenshots come from a demo
instance with invented data.

## Quick start

On a **Proxmox VE** host, one command creates a container with EventLetter and
PostgreSQL ([guide and settings](docs/installation-proxmox.md)):

```sh
bash -c "$(curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/proxmox/eventletter.sh)"
```

On a **Synology** or **QNAP** NAS with an Intel, AMD or 64-bit ARM processor
(versions up to 0.10.0: Intel and AMD only), paste one file into Container Manager
or Container Station ([Synology](docs/installation-synology.md),
[QNAP](docs/installation-qnap.md); not tested on a NAS yet).

On any other Linux server:

EventLetter runs as a Docker container next to PostgreSQL:

```sh
mkdir eventletter && cd eventletter
curl -fsSLO https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/compose.yaml
curl -fsSL https://raw.githubusercontent.com/TS-LU/eventletter/main/deploy/.env.example -o .env
# fill in .env, then:
docker compose up -d
```

Then put a reverse proxy with TLS in front of it. The step-by-step guide is in
[docs/installation.md](docs/installation.md); for a server managed with Plesk see
[docs/installation-plesk.md](docs/installation-plesk.md).

## Documentation

| For | Read |
|---|---|
| Administrators | [Installation](docs/installation.md) · [Installation with Plesk](docs/installation-plesk.md) · [Installation on Proxmox VE](docs/installation-proxmox.md) · [Synology](docs/installation-synology.md) · [QNAP](docs/installation-qnap.md) · [Configuration](docs/configuration.md) · [Upgrading](docs/upgrading.md) · [Backup](docs/backup.md) · [Troubleshooting](docs/troubleshooting.md) |
| Organisers | [Tips](docs/tips.md) · [Events](docs/events.md) · [Date polls](docs/polls.md) · [Templates](docs/content-templates.md) · [Campaign attachments](docs/campaign-attachments.md) · [Send to more recipients](docs/campaign-resend.md) · [REST API](docs/api.md) · [Instance keys](docs/admin-api.md) · [Two-factor sign-in and passkeys](docs/two-factor.md) · [Trash](docs/trash.md) · [Dossiers](docs/dossiers.md) · [Exports and archive](docs/exports.md) · [Roles](docs/roles.md) · [Theming](docs/theming.md) · [Newsletter editor (Keila docs)](https://www.keila.io/docs/) |
| Contributors | [Contributing](CONTRIBUTING.md) · [Development setup](docs/development.md) · [Architecture decisions](docs/adr/README.md) · [Working with upstream Keila](docs/upstream.md) |
| Everyone | [Features](docs/features.md) · [Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) |

The complete index is in [docs/README.md](docs/README.md).

## Contributing

Bug reports, ideas and pull requests are welcome. Please read
[CONTRIBUTING.md](CONTRIBUTING.md) first. Security issues go through
[SECURITY.md](SECURITY.md), not through public issues.

## Links

- Website: [eventletter.org](https://eventletter.org)
- Facebook: [EventLetter on Facebook](https://www.facebook.com/profile.php?id=61597428361978)
- LinkedIn: [EventLetter on LinkedIn](https://www.linkedin.com/company/eventletter/)

## Author

EventLetter is written and maintained by
[Tom Schockmel](https://github.com/TS-LU).

## Based on Keila

EventLetter is built on [Keila](https://github.com/pentacent/keila), the open
source newsletter tool by Pentacent. Campaigns, contacts, segments, sign-up
forms and sending come from Keila, and EventLetter keeps close to it so that
Keila's improvements and security fixes can be taken over. Thanks to the
Keila authors for their work. How the two code bases are kept together is
described in [docs/upstream.md](docs/upstream.md).

## License

EventLetter is free software under the
[GNU Affero General Public License v3.0 or later](LICENSE.md).
See [NOTICE.md](NOTICE.md) for the origin of the code and what is not
covered by the license.
