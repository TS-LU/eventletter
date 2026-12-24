# EventLetter documentation

## About the project

- [Features and status](features.md): what EventLetter is, what is available, what is planned
- [Roadmap](roadmap.md)

## Manuals

One guide per reader, in English, [Deutsch](manuals/de/installationshandbuch.md) and [Français](manuals/fr/guide-d-installation.md):

- [Installation guide](manuals/installation-guide.md) ([DE](manuals/de/installationshandbuch.md), [FR](manuals/fr/guide-d-installation.md)): from an empty server to a running instance
- [Administration guide](manuals/administration-guide.md) ([DE](manuals/de/administrationshandbuch.md), [FR](manuals/fr/guide-d-administration.md)): accounts, sending, updates, backups, security
- [User guide](manuals/user-guide.md) ([DE](manuals/de/benutzerhandbuch.md), [FR](manuals/fr/guide-de-l-utilisateur.md)): contacts, newsletters, events, polls, exports

## For administrators

- [Installation](installation.md): run EventLetter with Docker Compose
- [Installation with Plesk](installation-plesk.md): the same on a server that Plesk manages
- [Installation on Proxmox VE](installation-proxmox.md): one command creates a container
- [Installation on a Synology NAS](installation-synology.md): with Container Manager
- [Installation on a QNAP NAS](installation-qnap.md): with Container Station
- [Configuration](configuration.md): environment variables, email sending, sender domain
- [Upgrading](upgrading.md): update to a new version and roll back
- [Backup and restore](backup.md)
- [What you remain responsible for](operator-duties.md): duties of the operator, notes before the start, your own terms of use
- [Demo instance](demo.md)
- [Troubleshooting](troubleshooting.md): common problems and how to fix them

## For users

- [Tips](tips.md): good practice for contacts, events, privacy and theming
- [Events](events.md): create events, invite contacts and collect replies
- [Date polls](polls.md): find a date with invited contacts or with everybody who has the link
- [Sending a campaign to more recipients](campaign-resend.md)
- [Campaign and event templates](content-templates.md): keep texts and meetings you send again and again, and greet contacts by name with placeholders
- [PDF attachments for campaigns](campaign-attachments.md)
- [Theming](theming.md): logo, colours and fonts per project
- [REST API](api.md): event types and events through the project API key
- [AI assistants](ai-assistants.md): let an assistant read events and numbers of a project
- [Two-factor sign-in and passkeys](two-factor.md): protect your account with a second step, or sign in with a passkey alone
- [What's new window](whats-new.md): the notes shown once after an update
- [Trash](trash.md): restore deleted contacts, campaigns, drafts and polls within 30 days
- [Dossiers](dossiers.md): collect campaigns that belong together
- [Roles](roles.md): who may send, prepare, help or read in a project
- [Exports](exports.md): the archive as PDF, numbers as CSV and XLSX, lists of people and who may download them
- Campaign editor, contacts and forms (Keila documentation): https://www.keila.io/docs/

## For contributors

- [Contributing](../CONTRIBUTING.md)
- [Development setup](development.md)
- [Roadmap](roadmap.md)
- [Architecture decision records](adr/README.md)
- [Working with upstream Keila](upstream.md)
- [Maintainer checklist](maintainers.md)
