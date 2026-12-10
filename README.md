# Eventletter

Newsletters and event invitations for clubs and associations, based on
[Keila](https://github.com/pentacent/keila).

Eventletter combines a newsletter tool with event management in one
self-hosted application: send newsletters to members, invite them to
meetings, collect replies through personal links that need no account, and
keep track of who comes. Newsletters, contacts, forms and sending are Keila's;
Eventletter adds events, reminders, recurring dates, attendance lists, date
polls and theming, and stays close to Keila so that its updates can be taken
over.

![Event page with replies of the invited members](docs/images/event.png)

> **Status:** in active use by a club, version 0.3. The data model can still
> change before 1.0; upgrades are migrated automatically. See the
> [changelog](CHANGELOG.md) and the [roadmap](docs/roadmap.md).

## Features

**Newsletters** (from Keila)

- Campaigns with block editor, Markdown or MJML, templates
- Contacts with custom data, CSV import and export, segments
- Sign-up forms with double opt-in and captcha
- Sending through SMTP, Amazon SES, Sendgrid, Mailgun or Postmark
- PDF attachments for campaigns; segment and number of recipients in the
  campaign list

**Events** (Eventletter)

- Event types with defaults, for example "Monthly meeting"
- Reply modes opt-in, opt-out, explicit reply and information only
- Invitations by segment, personal reply links without an account,
  calendar file
- Invitation, update and cancellation emails with your own text, entry code,
  PDF files and an optional email template
- Reminders before the start or the reply deadline
- Recurring events (weekly, monthly, yearly), created as drafts
- Participant overview, change history, CSV export, attendance list for the day

**Date polls** (Eventletter, switched off until complete)

- Propose up to 20 dates, collect yes / if need be / no, then create the event
  from the chosen date

**Look and languages**

- Logo, colours and fonts per instance and per project
- Interface in English, German, French and further languages from Keila;
  reply pages and event emails also in Luxembourgish

The full list with the status of every feature is in
[docs/features.md](docs/features.md).

## Screenshots

All screenshots come from a demo instance with invented data.

| | |
|---|---|
| ![Events with expected participants](docs/images/events.png) | ![Campaigns with segment and recipients](docs/images/campaigns.png) |
| Events at a glance | Campaigns with segment and number of recipients |
| ![Attendance list](docs/images/attendance.png) | ![Theme editor with preview](docs/images/theme.png) |
| Attendance list for the day | Theme per project with preview |

<img src="docs/images/reply.png" alt="Reply page on a phone" width="320">

The reply page that invited people open from their email, without an account.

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
| Organisers | [Tips](docs/tips.md) · [Events](docs/events.md) · [Date polls](docs/polls.md) · [Campaign attachments](docs/campaign-attachments.md) · [Theming](docs/theming.md) · [Keila docs](https://www.keila.io/docs/) |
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

## License

Eventletter is free software under the
[GNU Affero General Public License v3.0 or later](LICENSE.md).
It is a fork of Keila by Pentacent. See [NOTICE.md](NOTICE.md) for the origin
of the code and what is not covered by the license.
