# Changelog

All notable changes to EventLetter are listed in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
EventLetter is maintained by [Tom Schockmel](https://github.com/TS-LU).
Each release names the Keila version it is based on. Upstream changes are listed in
[CHANGELOG.keila.md](CHANGELOG.keila.md).

## [Unreleased]

## [0.11.0] - 2026-12-27

An event can ask questions of its own, and the image is also available for 64-bit ARM. The update adds columns and a database trigger and needs no new setting; see [the upgrade notes](docs/upgrading.md#0110). Based on Keila 0.40.2.

### Added

- An event can ask up to five own questions (short text, a choice, yes or no) and the names of the guests, on the reply page and at the open registration. All are optional. Answers appear in the participant list and its CSV and XLSX files, not in emails ([questions](docs/events.md#questions-with-the-reply)).
- A question about health, such as allergies or access needs, is marked as such. Its answer needs an explicit consent, can be deleted on the reply page without giving up the place, and is erased seven days after the event. Other answers and guest names are erased after the retention period of the project.
- The questions and guest names appear only when the privacy details of the project are complete. The reply page links a privacy notice that guests can open without a personal link.
- The image is also built for 64-bit ARM (`linux/arm64`), for example for NAS models and single-board computers with such a processor. The image of each architecture is built and started with a database before a release is published.

### Fixed

- A null byte in a name on the registration page shows a form error instead of an error page.

## [0.10.0] - 2026-12-24

AI assistants can read a project, after a member signed in or with an API key. The access is off unless configured. The update adds two tables and two columns and needs no new setting; see [the upgrade notes](docs/upgrading.md#0100). Based on Keila 0.40.2.

### Added

- AI assistants can read events, email campaigns, contact groups and polls of a project through the Model Context Protocol (MCP) at `/mcp`. They get numbers, no lists of people, and cannot change or send anything. Off unless `MCP_ENABLED=true` ([AI assistants](docs/ai-assistants.md)).
- A member of a project connects an assistant by signing in (OAuth). The assistant then reads one project with the role of that person. Connections are listed under **My account** and, for responsible members, under **API Keys**, where they can be ended. A project API key works as well. `MCP_CLIENT_HOSTS` names the providers whose assistants may ask ([which assistants](docs/ai-assistants.md#which-assistants-may-ask)).
- A project can share the names, replies and poll answers of people with a connected assistant. The operator has to allow it (`MCP_PERSONAL_DATA=true`), and a responsible member switches it on in the project settings under **Privacy** after confirming three points. It is not available while a project of the instance names a special purpose or has not answered the question about it. Each retrieval is logged without names ([names and answers](docs/ai-assistants.md#names-and-answers)).

## [0.9.0] - 2026-12-24

Returned emails can be read from a mailbox through IMAP. The update adds one table and needs no new setting; see [the upgrade notes](docs/upgrading.md#090). Based on Keila 0.40.2.

### Added

- Returned emails (bounces) can be read from a mailbox through IMAP. A failed delivery is then shown for the participant and in the statistics; the contact is not changed. Off unless configured ([returned emails](docs/configuration.md#returned-emails)).

### Changed

- The header `X-Eventletter-Message` is reserved: a custom email header of that name is rejected.

## [0.8.0] - 2026-12-23

Installation on Proxmox VE with one command, guides for Synology and QNAP NAS, addresses with a random key for new public pages, a limit for public form submissions and further addresses for the interface. The update adds columns and needs no new setting; see [the upgrade notes](docs/upgrading.md#080). Based on Keila 0.40.2.

### Added

- The public pages of new forms, sent emails in the archive and event registrations have an address with a random key. Addresses shared before the update keep working and can be replaced per entry with a new one ([details](docs/public-addresses.md)).
- The API returns the address of a form in `public_url`.
- Installation on Proxmox VE with one command: a script creates a Debian 13 container, installs EventLetter with PostgreSQL and shows the address and the initial password ([guide](docs/installation-proxmox.md)).
- Guides and a ready compose file for a Synology NAS (Container Manager) and a QNAP NAS (Container Station) with an Intel or AMD processor ([Synology](docs/installation-synology.md), [QNAP](docs/installation-qnap.md)). The steps have not been tested on such a device yet.
- `URL_ADDITIONAL_ORIGINS` allows further addresses, such as an IP address or a name in a VPN, at which the editors, the contact import and adding a sender work ([configuration](docs/configuration.md#further-addresses)). The default stays as before: only the host name in `URL_HOST`.
- Public forms accept 60 submissions per visitor and hour, behind a reverse proxy named in `TRUSTED_PROXIES`.
- `MANAGED_SERVICE=true` for instances run for somebody else: the notes before the start then address the person who manages the instance and say what the provider takes care of. Off by default ([configuration](docs/configuration.md)).

### Changed

- A browser whose first language is Luxembourgish now gets the interface and the public pages in Luxembourgish, without choosing it first. A language set in the account or with `?lang=` still goes first.
- Links with the short ids that Keila used before 0.11.1 are no longer accepted. This only concerns databases taken over from such a version ([upgrade notes](docs/upgrading.md#080)).

### Fixed

- A page opened at an address that is not allowed says so, instead of staying without reaction.

## [0.7.0] - 2026-12-23

Open date polls for everybody with the link, events and polls as text in newsletters, an overview before sending, readable placeholders, sign-in with a passkey alone, a search in a project, a period after which the answers of a poll are deleted and the interface in Luxembourgish. The update adds tables and columns and needs no new setting; see [the upgrade notes](docs/upgrading.md#070). Based on Keila 0.40.2.

### Added

- Open date polls: a date poll can be answered by everybody who has its link, without being a contact ([guide](docs/polls.md#open-date-polls), [ADR 0037](docs/adr/0037-open-date-polls.md)). Choose **Anyone with the link** in the form. People enter a name or initials, mark each date and get a personal link with which they can change their answer until the poll ends and delete it at any time; an email address is optional, for that link and for the chosen date. Only organisers see single answers; numbers for others are off by default and appear only after the end, for dates with at least five answers. Answers are deleted 30 days after the end (0 to 90), addresses 14 days after it at the latest. The public page shows a privacy notice in English, German, French and Luxembourgish, sets no cookie and loads nothing from other addresses. Open polls need the privacy settings of the project including a link to its privacy policy, and are not available for political, religious, ideological or trade union purposes or when the poll can reveal sensitive information.
- `Keila.ReleaseTasks.purge_open_polls/0` and `delete_open_answers/2` repeat the deletions of open polls after a backup was restored ([docs/backup.md](docs/backup.md#open-date-polls-after-a-restore)).
- Date polls: invited people can compare the suggested dates with their own calendar on the answer page. They paste its subscription address (`https://` or `webcal://`), consent and see at each date whether something is already there; the chosen answers stay, and nothing is saved until they save. The server fetches the calendar once ([ADR 0038](docs/adr/0038-fetching-calendars.md)), keeps only the times and stores neither the address nor the result. It is off after the update until `POLLS_CALENDAR_CHECK=true`, only projects with complete privacy details and a privacy policy offer it, and open polls don't. Read [what you have to do first](docs/operator-duties.md#comparing-with-a-calendar).
- The names and answers of a poll are deleted some months after its end ([guide](docs/polls.md#how-long-answers-are-kept)). The period is set per project under **Project settings → Data**. New projects start with 12 months; existing projects have no period until somebody enters one, and the settings point that out. The title, the chosen date and the numbers stay. The emails about the poll lose their address, name, subject and text, also when a poll is deleted from the trash for good or a person is taken off the list. The poll page shows the date of the deletion.
- Closed and archived polls can be deleted. The question before it names the number of answers. The poll goes to the [trash](docs/trash.md) with the answers of the invited people, but without their remarks. The answers to an open date poll are deleted at once. An event created from the poll and a dossier that holds it stay.
- Polls keep a change history of what organisers did, shown at the end of the poll page: created, changed, opened, closed, archived, date chosen, event created, people added or removed, invitations and reminders sent, and for open date polls a new public link. It names the changed settings, never their content, and records nothing about answers. Members who may edit see who made a change. Entries are deleted after 12 months.
- Campaigns and campaign templates take placeholders that can be read: `%First name%`, `%Name%` and `%Email%`, in German `%Vorname%`, `%Name%` and `%E-Mail%`, in French `%Prénom%`, `%Nom complet%` and `%E-mail%`, in Luxembourgish `%Virnumm%`, `%Numm%` and `%E-Mail%`. Three buttons under the subject insert them at the cursor, in the subject and in every editor. Every spelling works in every language, in upper or lower case. If a contact has no name, the placeholder is left out with the space before it, so "Hello %First name%," becomes "Hello,". Placeholders written in Liquid, such as `{{ contact.first_name }}`, work as before.
- The dialogs for sending and scheduling a campaign warn about unknown placeholders such as `%Frist name%`, and about placeholders in the preview text, where they do not work.
- Newsletters: **Insert an event** in the campaign editor adds an upcoming event as finished text: title, date and time with the time zone, place and meeting point, and a button for the public registration or the link with more information. It works in every editor, also on phones, in the language of the event or another one, and never contains a personal link or the link of the online meeting. The text stays as it is when the event changes later; before sending or scheduling, the campaign says which inserted events were changed, cancelled or deleted, will have started or no longer take registrations.
- Newsletters: **Insert a poll** in the campaign editor adds a running or drafted poll as finished text: question, place, the dates, options or shifts, the time zone and until when people can answer. A newsletter never contains a personal answer link: for a poll for invited people the block has no button and says that they answer through the link in their invitation email, an open poll gets a button to its public page. It shows no numbers, names or results. Before sending or scheduling, the campaign says which inserted polls were changed or deleted, are not running yet or take no more answers.
- Emails about an event carry a calendar file (`event.ics`): the invitation, the update, the reminder, the confirmation of a registration, the email about a free place and the cancellation. The file of an update moves the entry that is already in the calendar, the file of a cancellation marks it as cancelled. People on the waiting list get it only with a cancellation; messages written by organisers do not carry it. The file contains no entry code and no names of participants.
- Next to the reply mode of an event, its type and its template, and on the check before invitations are sent, a short text says what the chosen mode means: who counts, and what happens to people who do not reply. For opt-out it names the number of people who are planned. The check links to the sender and the invitees when they are missing.
- On the day of a published event, the start page of the project shows it as "Today" with **Record attendance** as the main button, for everybody who may see participants, and lists the other events of the day with their times.
- Attendance list: **Still to record** shows the planned people without an entry, and the search can be cleared with one tap.
- Sign-in with a passkey alone: the sign-in page offers **Sign in with a passkey** once a passkey of the instance can be used this way. No email address, password or code is asked for; the device always checks the person with PIN, fingerprint or face. Password and code keep working. Passkeys added before stay a second step until they are removed and added again. Because a new password does not remove passkeys, the page after a password reset lists those that sign in without it, each with a button that removes it and signs out everybody who is signed in to the account. See [ADR 0039](docs/adr/0039-sign-in-with-a-passkey-alone.md).
- The page that shows the recovery codes of two-factor sign-in has **Download as PDF**: one A4 page with the codes, the address of your installation and the date. The file is part of the page, so the codes are not sent a second time and nothing is kept for the download.
- **Search** in the menu of a project finds events, polls and email campaigns by title, subject or place. Several words narrow the result, and accents do not matter. It finds the same titles as the lists a role opens, and a result is a link only if the role may open its page. Answers, replies, contacts and the trash are not searched. See [ADR 0040](docs/adr/0040-search-in-a-project.md).
- Administrators can download the latest backup on the page "Backups", encrypted with a public key of the operator ([ADR 0024](docs/adr/0024-backup-download.md)). It is off until `ops/backup.sh` finds that key: each run then also makes one encrypted copy, and the application, which cannot read it, hands it out. The page asks for the password again (and for a code with two-factor sign-in), allows three downloads per hour, emails every administrator and keeps a log for 12 months. The steps are in [docs/backup.md](docs/backup.md#download-in-the-browser).
- The state of the instance for monitoring has the new field `open_polls.deletion_overdue`: the number of open date polls whose answers, or email addresses of people who answered, are kept longer than allowed.
- The state of the instance for monitoring has the new field `polls.deletion_overdue`: the number of polls whose answers should have been deleted more than two days ago.
- Luxembourgish texts for two-factor sign-in: setting it up, confirming with a code, managing it, the reset by an administrator and the emails about it.
- Luxembourgish texts for signing in and registering including their emails, for passkeys and for user administration.
- Luxembourgish texts for contacts and groups, campaigns, the editors and templates, forms, senders, projects and account settings, and for the messages about wrong input.
- Luxembourgish texts for events, polls, dossiers, the trash, project settings, backups, the licence page and all other screens. All screens now have Luxembourgish texts; the visual email editor and its fill-in view still show English, and the notes of the "What's new" dialog appear in German.

### Changed

- Newsletters: before sending or scheduling, an overview shows sender, recipients with who of the group is left out and why, subject, content, attachments and time, each with a button to change it. The send button names the number of recipients. If something shown has changed meanwhile, for example a contact has unsubscribed or somebody else saved the newsletter, nothing is sent: the changed lines are marked and can then be confirmed. Without a sender, a subject or a recipient the button stays locked and says why.
- The event form is divided into sections with links to them: what and when, place, description, replies, places and registration, emails. The entry code moved to the section for the place, and **Save** is also at the end of the form. After a failed save, a line at the top names the sections to check and the cursor is in the first field with an error.
- The validation messages of an event (end or deadline on the wrong side of the start, signature key, fixed reply mode) are translated into German and French.
- The tests in CI keep their PostgreSQL database in memory. A runner of your own no longer collects one database volume for each run.

### Fixed

- Spelling of Luxembourgish texts: the final n where it belongs or is dropped, and a few verb and plural forms
- The calendar file of an event that was cancelled and then archived says that the event is cancelled.
- Attendance list: the searched name stays after an entry is saved, the three buttons of a person fit side by side on a phone, and the selected one is named as selected to screen readers. On phones the page no longer scrolls sideways.
- `ops/backup.sh` deletes old backups also when the backup folder is a symbolic link. Copy the new script to your server.
- The privacy notice of the open registration no longer says that the value derived from an email address "cannot be turned back into the address". It now says that the address cannot be read from this value alone, and that it is kept for about 24 hours.
- The open registration shows the right to object in a paragraph of its own, next to the form and in the privacy notice, with the contact for data protection from the project settings.
- Placeholders and Liquid in the subject of a newsletter also work where the layout repeats the subject, as in the title of the email. Before, some email programs and the public page showed `%First name%` there.
- The public page of a newsletter no longer greets everybody as "Jane", the name of the sample contact. It is rendered without a contact: placeholders are left out, and Liquid shows its default text.
- Poll page: the button that sends the invitations wraps on very narrow phones, so the page no longer scrolls sideways.
- Visual editor: switching from the code back to the canvas no longer fails with an error in the browser.
- Visual editor: the footer with the unsubscribe link stays at the end of the email. A section that was placed after it, in the code or on the canvas, now moves before it.
- Long buttons of two-factor sign-in wrap on narrow phones instead of running over the edge.
- Luxembourgish: the hints about the link of an online meeting name the appointment in the calendar with words the official dictionary knows, and "zeréck" is spelled the same way everywhere.
- The code step of two-factor sign-in uses the language of the account, not that of the browser.
- On narrow phones, long buttons in the boxes that explain the first steps wrap instead of making the page scroll sideways.
- Luxembourgish: the standard footer of a newsletter and the first text of a new one use the polite form of address.
- Some texts that were still shown in English in Luxembourgish, among them entries of the side menu and the export settings.
- On narrow phones, the project design page and the link to the campaigns of a dossier no longer make the page scroll sideways, and the buttons that add a series of dates and that start a poll wrap their text.
- Luxembourgish: older texts that still addressed the reader informally use the polite form, "confirm" and "installation" are worded the same way everywhere, and a sentence about the calendar entry has its final n right.
- On phones and tablets the settings of a form are no longer squeezed into a narrow column; below 1280 pixels the preview follows underneath.
- Event page: the "More" menu stays on the screen on phones and tablets.
- Printable attendance list: on phones it fits the screen; the three marks become narrow columns with upright labels. The printed page is unchanged.
- A few texts that had no German, French or Luxembourgish translation, among them the notice on how to withdraw a consent in event emails. The translation templates are up to date again and CI checks that they stay so.

### Security

- Plug is updated from 1.20.6 to 1.21.0. Other local users of the server could read files while they were uploaded (CVE-2026-155471, rated low). The limits for requests are unchanged for uploads and for JSON; text fields of forms with file uploads are now limited to 1 MB, like other forms.
- The limits per IP address for wrong passwords, the public registration for events and wrong keys of the instance API count an IPv6 address with its whole /64 network. One connection usually has that many addresses and could use another one for each attempt. The limit per email address at the sign-in was not affected.

## [0.6.0] - 2026-12-23

Date polls and events: a link to the online meeting, an email about new answers, polls without "if need be", and the reason why a date is the best. The update adds columns and one table; see [the upgrade notes](docs/upgrading.md#060). Based on Keila 0.40.2.

### Added

- Events and polls take a link to an online meeting, only as a complete `https://` address. The invitation and the other emails name it, and so does the calendar file, where it also is the place when none is entered. It is not sent for a cancelled event, to people on a waiting list or in the email that asks to confirm a registration. It is copied with the event, the series, the template and the event created from a date poll, and is part of the REST API (`online_meeting_url`), the exports and the archive. The reply page of an event and the answer page of a poll show it as "Open the meeting" with the name of the server, until two hours after the event or the fixed date has ended; archived events and polls do not show it. The public registration page only says that people with a place receive the link by email.
- A poll can email the people responsible for the project when new answers arrive. It is off unless it is switched on for the poll, comes at most once an hour, and states how many people answered, without names. For an anonymous poll it only says that there are new answers. Answers that organisers enter themselves do not count. The email is a system email of the instance, so the poll needs no sender for it.
- Date polls: **Offer “If need be” as an answer** in the form can be switched off. People then answer only yes or no: on the answer page, in answers entered by organisers, in the results, when the date is chosen and in the downloads. The setting is on for existing and new polls and can be changed until the first person has answered.
- Date polls: while people answer, the page says how many dates they have answered ("3 of 8 dates answered"). The text and the save button stay in view at the bottom of the screen after the first choice.
- Date polls: the poll page names the best date with its numbers and says why it is the best, for example "Most yes: 7. The next best date has 5." The page for choosing a date says the same, or names the date that is better. In an anonymous poll, this appears only together with the numbers.

### Changed

- In an event template, the field that was called "Link (e.g. video call)" is now "Link with more information (optional)", next to the new field for the online meeting. Links already entered stay where they are.

### Fixed

- When several dates of a poll are equally good, the form for closing the poll no longer selects the first of them.
- When only one of several dates of an anonymous poll has enough answers to show its numbers, it is no longer called the best date, highlighted or selected in advance.
- On tablets and computers, the page of a poll with many dates no longer scrolls sideways; only the table does.
- Screen readers name the best date on the answer page of a date poll.
- On phones, the form for an event template no longer scrolls sideways.
- The checkboxes in the poll form sit beside their labels, not above them.
- Confirming a sender address through a shared Amazon SES sender uses the access key of that sender.

### Security

- The access key and the secret of a shared Amazon SES sender could appear in the application log. This is fixed, also with `LOG_LEVEL=debug`. The passwords and keys of all senders are now hidden when the settings of a sender are written to the log. If you use such a sender, replace its access key and check your old logs; see [the upgrade notes](docs/upgrading.md#060). Installations without a shared Amazon SES sender are not affected.
- The HTTP client hackney is updated from 4.12.5 to 4.15.0. It fixes three advisories rated high, by which a server that EventLetter contacts could use up memory or processor time (CVE-2026-141131, CVE-2026-147783, CVE-2026-150083). EventLetter uses hackney only to confirm sender addresses through a shared Amazon SES sender.

## [0.5.8] - 2026-12-22

A privacy release: anonymous polls name nobody, in the stored data and in the numbers. Read [the upgrade notes](docs/upgrading.md#058) before updating. Based on Keila 0.40.2.

### Changed

- Anonymous polls show the counts only after the poll is closed and only from three answers on: on the poll page, the answer page, the list of polls, in downloads, the archive PDF and the project export. This also applies to polls that are already running. The hint on the answer page says so. While such a poll runs, a date cannot be chosen from the poll page. An option that fewer than three people have answered, for example a date added later, shows no numbers; in a vote or a choice this hides all numbers, and an answered anonymous choice takes no new option. Anonymous polls no longer take a limit of places, because a full option tells what a person chose. Existing limits stay until they are removed, and both the answer page and the form say what they can reveal; a draft with a limit cannot be opened before it is removed.

### Security

- Anonymous polls: the stored answers no longer carry the time or the order in which they were given, and the stored emails of such a poll no longer contain the personal answer link. Answers already stored are rewritten by a migration on update; no answer changes. The log of the application no longer contains personal links of polls and events. What the protection covers and what not is described in [docs/polls.md](docs/polls.md#anonymous-polls).

### Fixed

- Luxembourgish: texts of the contact list, of contact groups without a rule, of the invitation counts of a date poll and of the confirmation of a date were still shown in English.

## [0.5.7] - 2026-12-22

Fixes for date polls, events, contacts and the CSV import. Based on Keila 0.40.2.

### Changed

- The results of a date poll or vote count the people on the list, the invitations sent and the open answers separately. When no invitation has been sent by email, the page for choosing a date says that there is nobody to tell. The table export of a date poll or vote lists the people on the list and the people invited separately.

### Fixed

- On narrow phones, the answers of a date poll ("if need be", in French "Si nécessaire") no longer run out of their buttons: the three answers are stacked.
- The answer page of a poll, the reply and registration pages of an event and the emails that show a time name the time zone and its offset from UTC.
- A contact group without a rule contains every contact of the project. The form for a new group and the editor of a group without a rule now say so and show how many contacts that is. Which contacts a group contains is unchanged.
- The four date fields of the event form (start, end, reply deadline, changes allowed until) have their label attached, and an error message is announced with its field.
- A contact search without hits says so and offers to clear the search. Empty tabs for unsubscribed and unreachable contacts say that there are none.
- After saving or cancelling a contact, the list opens again with the same tab, search, page and sorting.
- If the connection is lost after a CSV file was chosen for the import, the page asks to choose the file again.

## [0.5.6] - 2026-12-20

Phone sign-in pages without the logo tile. Based on Keila 0.40.2.

### Changed

- On the sign-in pages on phones, the logo no longer sits on a bordered tile. It stands directly on the tinted masthead, in the light and the dark appearance. The masthead and the top edge of the form card now use the accent colour of the instance theme (`THEME_ACCENT_COLOR`) instead of a fixed green. The desktop layout is unchanged.

## [0.5.5] - 2026-12-20

Sign-in pages on phones, Luxembourgish as interface language, designed system emails and guides. Based on Keila 0.40.2.

### Added

- Three manuals in English, German and French in `docs/manuals/`: installation guide, administration guide and user guide. They gather the steps in one place and link to the detail pages. They are published with the documentation update, without a release.
- Luxembourgish ("Lëtzebuergesch") can be chosen as the language of the interface, in the account settings and with `?lang=lb`. Texts that exist in Luxembourgish (events, polls and some EventLetter screens) are shown in Luxembourgish; all other texts stay in English, never empty. A browser that asks for Luxembourgish first still gets German or French until the screens are translated, so Luxembourgish is only used when chosen. The system emails follow the language of the page.

### Changed

- The emails of the system (confirm account, confirm email address, reset password, sign-in link, confirm sender address) are now designed emails with an HTML and a plain text part: the name of the instance on top, a heading, one clear button, the link to copy underneath, a note for anybody who did not ask for the email, and a small footer. They work in the light and the dark appearance and on phones. They load no images and have no tracking.
- The texts of these emails say "EventLetter" (or the name of the instance) everywhere. Before, the name was replaced in each translation by hand, and the subject of the sender confirmation and several languages still said "Keila". The new texts are in German, French and Luxembourgish and fall back to English in other languages.
- The display name of the sender of these emails is the name of the instance.
- The system emails use the name and the colours of the instance theme. Colours with too little contrast for a button are replaced by the neutral EventLetter colours.

### Fixed

- The sign-in pages on phones and small tablets: a tinted header carries the logo on a tile, the form sits in a card that overlaps the header, the title is centred, and input fields and buttons are larger for touch. The choice of appearance follows below the card. The wide layout with the brand bar is unchanged.

## [0.5.4] - 2026-12-19

New sign-in pages. Based on Keila 0.40.2.

### Added

- The sign-in page has a button in the password field to show the password
- The sign-in pages have a switch between automatic, dark and light appearance

### Changed

- The sign-in, sign-up and password reset pages, and the code step of two-factor sign-in, have a new layout: the logo of the instance stands in a panel on the left that looks like the side menu, the form on the right is compact and uses the surfaces of the interface; on phones and tablets the panel becomes a header
- In German the sign-in page and its button say "Anmelden" instead of "Einloggen"
- On the sign-in page the main button fills the width and the link to reset the password sits directly under it

## [0.5.3] - 2026-12-19

A small release for the logo and the sign-in language. Based on Keila 0.40.2.

### Added

- An instance can set a second logo for dark mode (`THEME_LOGO_DARK_FILE`); it is shown in dark mode in place of the normal one

### Changed

- In dark mode a logo stands directly in the header, without a panel or border

### Fixed

- A browser that sends only a regional language such as `de-DE` gets the pages in the base language (German) instead of English

## [0.5.2] - 2026-12-19

A fix release. Based on Keila 0.40.2.

### Fixed

- In dark mode, a logo with dark parts sits on a panel in the colour of the page instead of a white box
- The image build works again with the current npm, which refuses git dependencies unless they are allowed

## [0.5.1] - not published

The tag `v0.5.1` was set before the release checks passed. There is no release and no
image for it; the changes are in 0.5.2.

## [0.5.0] - 2026-12-18

The checked state after several rounds of fixes: no new features. Based on
Keila 0.40.2.

### Changed

- The instance holds at most 3 SMTP connections open (1 to 5) at the same time; `SMTP_MAX_CONNECTIONS` changes this (before, up to 100 delivery jobs ran in parallel)
- The demo does not preselect "Stay signed in on this device"
- The application in the container runs as an unprivileged user instead of
  root; see the upgrade notes
- Its Erlang node only listens inside the container
- Confirmation and withdrawal links of forms work only after a click on the
  page, also links in emails that were already sent
- Creating an API key or an instance key and signing in as another user ask for
  the password again, with two-factor sign-in also for a code
- Turning two-factor sign-in off or setting it up anew signs out all other
  sessions
- Preview emails of campaigns can be sent 30 times per hour and project

### Fixed

- Reminders for large events have a longer time limit; form redirects after the confirmation email or a failed confirmation follow the same address check; welcome emails show typed values as plain text; a failed download of a notification certificate no longer raises an error
- Sender addresses with an apostrophe show correctly in the sender page
- Screen readers: the menu buttons, the logo link, the search field, the sort and row buttons of the contact list have names; the menu buttons no longer carry a wrong state
- Text contrast of the beta badge, the best-date headers of polls and the figures of campaign statistics
- A sender with a rate limit of zero or less is refused; it stopped sending for the whole instance
- A segment cannot be deleted while a campaign that uses it is in the trash, also one that was sent
- Reminders are written and queued together; the notices of events and polls wait during maintenance
- Colors and addresses of a public form are checked; a value of the contact cannot change the address of the redirect
- Values that a visitor typed into a form are plain text in the double opt-in email
- Removing a file of a content template checks the current role, and the editors check the sign-in for what they pass on
- Amazon SES notices with signature version 2 are accepted, and certificate addresses need HTTPS
- The contact export is not cached and is not cut off after fifteen seconds; a leading line break no longer passes as a formula in CSV files
- Dates without a time show the same day in every time zone
- Downloads of an archive page are allowed in the sandbox rule as intended
- Large invitation, update and delete runs no longer stop after 15 seconds
- `TRUSTED_PROXIES` also takes address ranges; the demo counts visitors by
  their address again
- Messages and reminders of an event also reach people who signed up through
  the open registration
- A deleted contact no longer keeps a place in a helper list or a limited choice
- The API checks contact groups and filters before it saves them, and says when
  a new capacity is too small
- Visual editor: images with special characters or commented-out parts are
  edited correctly, a loading error is shown, and an image in use is not deleted
- A campaign cannot be sent while a PDF is still uploading
- Social icons, campaign settings, long file names on phones, dates across the
  turn of the year and the click chart are shown correctly
- A segment used by a campaign that is not sent yet, also one in the trash, can
  no longer be deleted, so no draft ends up addressed to everyone
- Events: cancellation emails survive archiving, a changed reply mode applies
  to people without a reply, and simultaneous replies, test emails and
  attachments no longer get into inconsistent states
- Polls: entered, removed and simultaneous answers stay consistent
- Contacts and templates: simultaneous API changes, interrupted copies, import
  line numbers and filters are handled correctly
- A campaign is not sent or scheduled when its recipient segment changed or was
  deleted in the meantime
- Rejected or interrupted changes to campaigns, copies and schedules leave no
  partial state
- The segment editor keeps invalid input visible instead of saving an earlier
  state, and no longer crashes on saved extra fields
- Simultaneous bounces count towards the limit for unreachable contacts
- Forms for polls and helper lists keep the kind and entered rows after an
  input error, and the editor handles removed rows and keyboard use correctly
- Two first saves of the settings no longer collide
- The nightly clean-up of sent messages continues after a large batch
- Calendar files keep commas and semicolons in links
- Project exports report a failed write, and settings, statistics and daily
  checks load only what they need
- The update check, the backup retention and the operating status handle
  unusual dates correctly
- Invitations, updates and cancellations are stored together with their send
  jobs, so an interruption cannot leave them unsent
- A sign-up whose confirmation email fails can be repeated at once
- An email that failed for good is no longer shown as pending
- Automatic reminders are not sent after the date they remind of
- Skipping or deleting the template of a series no longer stops new dates
- Two changes at the same time can no longer create a double or returning date
  in a series
- The button to create a shared sender fits the width of a phone
- No email is sent to a contact that is deleted while the email is prepared
- Deleting a user also removes the uploaded files of the projects that are
  deleted with the user
- The upgrade also links confirmation emails of waiting sign-ups that belong to
  a contact
- Registration accepts first and last names of up to 50 characters, the length
  contacts can hold
- Removing a saved helper shift leaves a valid form
- A corrected registration form keeps the number of guests
- Poll cards on phones follow the chosen order
- A refused logo no longer saves the other design changes
- The public poll page shows the design of its project
- The layout assistant no longer overwrites neighbouring fields
- The container no longer counts as unhealthy when the status routes are off
- The demo example starts the current version
- Links to the source code point to the running version everywhere
- A failed update check keeps the last known result
- The setup answers with its error message when the instance is not initialised
- An IPv4 range written as IPv6 address works for instance keys
- Copying a key only reports success when the text reached the clipboard
- Field labels in the contact and form editors select their own field
- Form fields and choices can be moved with the keyboard, and editor types can
  be chosen with it
- The plain text preview keeps text between angle brackets
- A visual newsletter used as template opens in the visual editor
- Tool buttons are large enough to touch
- Saving in the newsletter assistant leads on to the check
- The day of an all day poll no longer moves to the previous day in the PDF
- Counted clicks appear in dossiers and exports; the weekly curve is hidden when
  only totals remain
- Turning off counting in a project also stops it for newsletters already sent
- The campaign editor and the API no longer say that clicks are never counted
- The delete dialogs say that a copy stays in the trash
- Actions that a role or the draft state does not allow are no longer offered
- The project name shows on phones, the menu marks only the current page and
  stays usable on tablets before the script has loaded
- A print view no longer marks the release notes as read
- The list of projects loads with fewer database queries
- Main buttons keep readable text while hovered or pressed
- The API description names the total `count` of lists
- A change of the number of places appears in the event history with its author
- Confirmations and cancellations no longer announce files that are not attached
- The send check does not count confirmed sign-ups as new invitations
- Temporary bounces show in the delivery state of invitations
- The connection check says when the sign-in was not checked, and a test email
  that cannot be rendered is no longer reported as sent
- The text version of visual campaigns contains the unsubscribe address
- Saving right away and saving as a template include the latest changes of the
  visual editor and the fill-in editor
- An event keeps its time zone when the form does not list it
- An invalid local time no longer removes the planned send time
- The API refuses a new send time for a campaign that was already sent
- The hint about an outstanding event update stays after a reminder
- A successful sign-in no longer resets the hourly limit for warning emails
- The email about a changed second factor no longer announces a sign-in with
  the password only, and the lock email names time and offset exactly
- A second activation link shows "not found" instead of an error
- A refused project creation keeps the entered name; the demo and the password
  page no longer lead to pages that are not there
- A shorter planning horizon no longer deletes the source date or existing
  drafts of a series
- Turning drafts into templates skips campaigns that were scheduled meanwhile,
  and refuses unknown options
- Files of a campaign can no longer be removed once sending has started
- Saving an event template keeps the change deadline and the access code setting
- Two people changing a dossier at the same time no longer mix their selections
- Long titles no longer stop the confirmation of a sign-up; long links and
  group names fit
- A test instance with the Mailpit add-on no longer sends project mail through
  the external server of a sender
- The Compose setup uses the sender address again when no SMTP user is set
- Large invitation lists and resends no longer fail on the size of one insert
- A restart after an interrupted upgrade no longer stops on a half built index
- The backup script reports a failed run when the target cannot be opened or
  temporary files remain, and refuses ambiguous upload paths
- A new installation needs `KEILA_PASSWORD` and no longer writes a generated
  password to the log; the session cookie is secure behind HTTPS
- A shared project always keeps a responsible person, and the export level is
  confirmed against the current value
- A project is only created together with its purpose
- Automatic revocation of instance keys appears in the history
- Deleting a contact also removes name, address and content from the mail
  that was sent to it
- Images of a deleted project are removed and no longer delivered
- Sign-ups that were never confirmed or that were cancelled are removed with
  their confirmation email
- A confirmed sign-up takes its confirmation email with it, and sign-ups that
  wait during the upgrade are linked to theirs
- Expired entries of the trash cannot be restored; a negative retention period
  for messages is refused
- Published events without invitations keep removed registrations for the
  retention period and tell confirmed people about a cancellation
- Expired sign-ups take their confirmation email with them, and confirming
  checks the consent that is required now
- The preview of further recipients no longer puts addresses into the address
  bar; the PDF of an event no longer shows the time of single replies
- Private remarks of poll answers are not shown to others after a change of
  the visibility
- A poll linked to an event, limits of choices and places, deleted
  participants, drafts of event messages and cancelled events are checked
  again when something is saved at the same time
- Event and poll mail is no longer sent to an old or unsubscribed address
- A sender with waiting messages can no longer be deleted
- A bounce that failed half way is completed on the next attempt
- Poll invitations and reminders are queued together with their record
- Newsletters that wait after a hold or maintenance are no longer sent on
  their own, and can be planned or sent again from the editor
- A segment that a scheduled campaign uses can no longer be deleted
- The CSV import treats only the status "active" as active
- Sending to more recipients, series dates, imports and withdrawals respect
  the limits of a registration for a single event
- The segment filter for complaints counts complaints only
- A resend after a correction uses the current recipient selection
- Saving a contact no longer rounds large whole numbers in the additional data
- Stored time zones outside the short list are no longer replaced
- Changing attachments keeps unsaved input of an event template
- Actions for single poll participants and shared poll notes are shown on phones
- The invitation preview keeps the choice to include inactive contacts
- Enter on the cancel button no longer confirms an editor dialog
- A form error keeps the selected email layout and shows input under the right
  field
- Event templates with zero places or an empty title can no longer be saved
- Clicking the label of the campaign data no longer changes the recipient choice
- Consent and privacy texts describe exactly which contact data are deleted and
  when
- An optional selection field stays empty without input
- An interrupted first start no longer skips the creation of the administrator
- The dossier reports invitations as sent only when they were sent
- The event page counts and filters the waiting list
- The focus stays on the button after moving a form field with the keyboard

### Security

- Keys of mail providers and recipient addresses are kept out of the logs
- Links in the old ID form are only accepted for the types that Keila knows
- A confirmation link of a form shows nothing without its signature, works
  once, and an error page never shows stored contact values
- Withdrawing the consent ends old personal links
- An API key needs the right to send before it changes the emails of a form
- Checks of roles, API key rights, repeated password entry and the visitor's
  address behind a reverse proxy are stricter
- Without double opt-in, a public form no longer overwrites stored values of an
  existing contact; it only fills empty fields
- Without double opt-in, a public form no longer reactivates a contact that
  unsubscribed
- The SES webhook can be limited to your own SNS topics with
  `SES_SNS_TOPIC_ARNS`

## [0.4.6] - 2026-12-17

Based on Keila 0.40.2.

### Changed

- Summaries and reports name only link targets that are written in the email
  or its layout. Targets filled in per recipient are counted together.

### Fixed

- The application log no longer contains the address of a recipient when an
  email cannot be sent.
- A changed export or retention setting is stored together with its log entry,
  or not at all.
- The shipped text layout shows the unsubscribe link. Layouts copied from it
  before work without changes.
- Dossiers count people planned by an opt-out invitation as invited.
- Event reports list the number of deleted contacts.
- Event times in the archive PDF name their time zone.
- The list of events shows guests next to the expected contacts.
- A scheduled email in a dossier is no longer shown as a draft.
- The delivery filter of a poll counts and names only the shown people.
- The list of polls names votes and choices as such, not as dates.
- The trash and the image library no longer look empty after the last entry of
  a page was removed.
- The list of campaigns and the list of contacts need fewer database queries.
- The list of events, the start page of a project and the date emails of polls
  need much less data from the database. Two new indexes on the participant
  lists are created during the update.
- The project export is built on disk, and the segment editor and the history
  of an event read only what they show.
- Folders of a project export that a stopped application left behind are
  removed at the next start.

## [0.4.5] - 2026-12-16

Based on Keila 0.40.2.

### Added

- Emails that the mail server refuses for the moment (a 4xx reply, for example
  greylisting) are tried again over about a day before they count as failed; the
  statistics of a campaign show how many wait
- Keys of the whole instance for monitoring and operation, with chosen rights,
  an end, revocation and a history. Off unless `ADMIN_API_ENABLED` is set
- Health checks at `/health/live` and `/health/ready`, and with a key the state
  and numbers of the instance (also in the Prometheus format), without personal
  data
- Sending of the whole instance can be held and released with a key or, for the
  release, by an administrator in the browser; a band says so and the
  administrators get an email. `SENDING_START_HELD` starts the instance with
  held sending, for example after restoring a backup
- A maintenance mode, switched with a key: visitors get a maintenance page,
  nothing is sent and the job queues rest, so that the database can be backed up
  without stopping the application. Unsubscribing and links in emails keep
  working. Administrators can end it in the browser
- A project setting for how long it stays stored who opened or clicked
  (90 days unless chosen otherwise, 7 to 365)

### Changed

- Opens and clicks of single persons that are older than this period are reduced
  once a day to numbers per newsletter and link, and removed from the history of
  the contacts
- Links and images in emails sent before version 0.4.3 still lead to their
  target, but opens and clicks are no longer recorded for them

## [0.4.4] - 2026-12-16

Based on Keila 0.40.2.

### Added

- `CRON_OFFSET_MINUTES` shifts the timed jobs of an instance, so that several
  instances on one server do not run them at the same time
- A project can count clicks per link without knowing who clicked (tab "Data"
  of the project settings, off unless chosen). The link is the same for every
  recipient, there is no pixel, and only newsletters with at least five
  recipients are counted
- Notes for operators on counting clicks, with a sentence for the privacy notice

### Changed

- Deleting a contact also removes the remarks this person wrote in date polls
  and choice polls; the answers stay in the count. Remarks of contacts deleted
  earlier are removed once during the update

## [0.4.3] - 2026-12-16

Based on Keila 0.40.2.

### Added

- A command sets up the first project, its responsible person and, if wanted,
  an SMTP sender, and prints a link that sets the password, without open
  registration and without email

### Security

- The editor pages carry less data about the project
- The file library checks the sign-in again before it stores or deletes a file
- A link to reset a password works once, also when it is sent twice at the
  same moment
- Postgrex 0.23.1, which fixes a published security advisory

### Changed

- New API keys only read unless you choose more, and expire after 90 days.
  Keys that exist are not changed
- Opens and clicks are no longer measured: new emails get no tracking pixel and
  no rewritten links, for new and for existing projects. The tracking levels
  that follow need a legal basis first. Statistics of campaigns that were sent
  before keep their numbers
- Opening an unsubscribe link no longer unsubscribes by itself. The page asks
  for a click; the one-click button of mail programs works as before
- Phoenix LiveView updated to 1.1.36
- The checks for each pull request wait less for a free runner: the image is
  built in pull requests only when its build changes and otherwise once after
  the merge, the checks share a job with the image build, the test cache is
  reused after a dependency update, and fewer tests run at the same time

### Fixed

- The pages for API keys can be used on phones: the list no longer squeezes the
  text, the box with a new key is readable in the light appearance, and the
  choices are large enough to tap
- The calendar export no longer stops on a character with many combining
  marks, and its lines are never longer than 75 octets
- The export of contacts as CSV no longer writes text that a spreadsheet
  program could read as a formula (a leading `=`, `+`, `-` or `@` gets a `'`)
- A campaign email that is waiting to be sent is no longer sent once the
  contact has unsubscribed, was deleted or has a new address
- A bounce no longer replaces the status of an unsubscribed contact
- Members who help can no longer enter the replies or answers of other people.
  They still record attendance
- Turning drafts into templates deletes the drafts only for responsible
  members
- Deleting a user stops when the project of another account would be deleted
  with it, and deletes nobody
- A backup run that fails or is interrupted no longer removes or damages an
  earlier backup, and only one run works at a time
- The backup script ends with an error when old files cannot be deleted or the
  status file cannot be written, and keeps backups for the full number of days
- The archive of the uploads also has files that were deleted while the backup
  ran
- Without captcha keys, sign-up, password reset and public forms no longer show
  the test widget of hCaptcha or ask hCaptcha to check it
- Opening many different personal links in one browser no longer ends in an
  error

Copy the new `ops/backup.sh` to your server.

## [0.4.2] - 2026-12-13

Based on Keila 0.40.2.

### Fixed

- The check before sending no longer warns about a missing attachment when a
  text only contains the letters "en", as most German texts do

### Security

- Permission check in the editors

## [0.4.1] - 2026-12-13

Based on Keila 0.40.2.

### Added

- Events with limited places can keep a waiting list. Free places go to the
  people waiting, who get an email
- People can bring guests, as many as the event allows. Guests take places
- Events have a meeting point and, for events of others, an organiser
- Open registration: a public page where people register with name and address
  and confirm by email. New contacts from it are kept apart from emails to all
  contacts, and the form names who is responsible for the data
- Privacy by default for the open registration. A project names who is
  responsible, the address and email for privacy requests, the supervisory
  authority and, if there is one, the data protection officer; without these
  the registration cannot open. The purpose of the organisation is asked when
  a project is created and can be changed in **Settings**, **Privacy**; every
  change is logged. For a political, religious, ideological, trade union or
  other special purpose the form asks for an explicit consent that is never
  pre-ticked. The consent can be withdrawn on the reply page and with a link
  in every email of the event; then the person is signed out and the name and
  address are deleted
- Registrations are deleted after a retention period, 3 months by default,
  longer only with a written reason. Name, address and the emails to that
  address in the send log go; the number of participants stays
- A privacy notice in two stages: a short text next to the form and a page
  with all details. The last name can be optional. The confirmation email
  says what happens without confirmation and who is responsible
- Public registration, confirmation and reply pages link to the source code of
  the running version (AGPL-3.0 section 13)
- "Important notes before the start" for the first administrator of an
  instance: what running an instance means, the typical duties of an operator
  and what the software does by default. The page has to be read to the end
  and is acknowledged once. It adds no terms of use and does not limit the
  rights under the AGPL; the acknowledgement is stored with version, time and
  account. The text is available in English, German, French and Luxembourgish
- Terms of use of the operator at the registration of an account: with
  `TERMS_FILE` (a Markdown file) the form shows the text, asks for a tick and
  records it. Without the file there is no such step
- A page for operators with their duties: [operator-duties.md](docs/operator-duties.md)

### Changed

- People who only registered for an event cannot be reached by campaigns any
  more, except through the contact group of that event until the event has
  ended, and are not invited to other events or polls
- The controller and the link to the privacy policy moved from **Data** to
  **Privacy** in the project settings
- A logo with dark lettering gets a light surface behind it in dark mode, and a
  wide logo is left out of the narrow side bar.
- The mark is green everywhere, the error page follows light or dark, and the
  picture shown when a link is shared has the current mark.
- Better contrast in the footer of public pages and on the active contacts tab,
  and larger touch targets in the email preview.
- The Luxembourgish texts use the official spelling ("Dir", "Iech", "Mir").
- The poll form works like a small editor. Options and tasks can be sorted by
  dragging, places are limited with a switch and set with plus and minus, dates
  are picked in a calendar, and a preview shows what invitees will see. On
  phones the buttons stay in one row at the bottom of the screen.
- The administration says "Polls" wherever all kinds of polls are meant: on
  the start page of a project, in dossiers, the trash, the activity list and
  the PDF files. "Find a date" stays one kind of poll

### Fixed

- The compose file passes `BACKUP_KEEP_DAYS` and `SOURCE_CODE_URL` on to the
  app; before, they only worked outside Docker. An empty `SOURCE_CODE_URL`
  means the tag of the running version
- Dates are written in the same language as the rest of the page.
- The demo follows the language of the browser and no longer offers to create
  a project.
- The sign-in form of the demo is filled in, so one click signs in.
- In the light appearance, notes, "What's new" and other formatted texts are
  readable again. They were pale grey on white and their headings white.
- The menu "Account and info" is tidier: the appearance switch is below the
  other groups with the same kind of heading, the rows are closer together and
  German says "Konto" instead of "Account".

The texts of the privacy notice and of the consent are not legal advice. Have
them checked for your organisation.

## [0.4.0] - 2026-12-13

Based on Keila 0.40.2.

### Added

- Votes with yes, no and abstain, choices with single or multiple answers and
  helper lists with tasks or shifts, next to date polls. Options of a choice or
  a helper list can have a limited number of places
- Participants can be kept from seeing the results until the poll is closed
- Helpers get a reminder on the day before their shift. A helper list can be
  printed and linked to an event

### Changed

- The menu entry "Date polls" is now "Polls"
- The public German pages for replies, polls, registrations and forms address
  people with "Sie". Sign-in emails for the administration keep "du"

## [0.3.18] - 2026-12-13

Based on Keila 0.40.2.

### Added

- Roles in a project: responsible, editing, helping and reading. Set them
  under "Project settings", tab "Members"
- Administrators add members to a project there. Until now a project had only
  the user who created it
- [A guide to the roles](docs/roles.md). Everybody who is a member today stays
  responsible, so nothing changes until a role is chosen

## [0.3.17] - 2026-12-13

Based on Keila 0.40.2.

### Added

- A page "Licence and notices" with the copyright holders, the missing warranty
  and links to the licence and the source code

### Changed

- Markdown is rendered with MDEx, which follows CommonMark. Emails look as
  before in the usual cases. Differences: attribute lists of the form
  `{: .class}` are no longer read and appear as text, an address with a space
  in it is no longer a link, `__` or `_` inside a word stay as written, and
  `www.` addresses and email addresses become links too
- Keila is named in one place of the interface, on the new page "Licence and
  notices" under "Account and info". Headers, footers, menus and error pages do
  not name it any more
- New layouts and emails start without the line "Powered by Keila". Layouts and
  emails that exist keep their text
- Public pages and embedded forms show a small link "Source code", with or
  without an own theme
- New emails and templates start with neutral example texts and with pictures
  that come with EventLetter. Nothing is loaded from keila.io any more
- Placeholders and the API description use EventLetter and example.org

### Security

- Replaced Earmark, which is no longer maintained and does not escape the
  values of attributes (EEF-CVE-2026-48591)

## [0.3.16] - 2026-12-13

Based on Keila 0.40.2.

### Breaking changes

- Participant lists, poll results and the ZIP file of a project are off until
  the operator sets `EXPORTS=full`. The default allows numbers and the archive
  as PDF only. See [upgrading](docs/upgrading.md#0316)
- `TRASH_DAYS` is new and optional. It sets the longest time a deleted item
  stays in the trash, by default 30 days
- The image is about 60 MB larger. It now contains Typst, which writes the PDF
  files

### Added

- Settings of a project have a tab "Data": the days a deleted item stays in
  the trash and what the project may export
- The variables `EXPORTS` and `TRASH_DAYS` set the limits for all projects
- The forms of emails, events and date polls let you choose dossiers or create
  a new one
- A log of exports with personal data and of changes of the export level
- The numbers of an email, an event, a date poll, a dossier and the campaign
  statistics can be downloaded as CSV and XLSX. They name no person
- A sent email, an event, a date poll and a dossier can be saved as a PDF for
  the records, with the text of the email, the numbers, the history and the
  attached PDF files. It names no recipient or participant
- Participant lists and poll results can also be downloaded as XLSX. CSV files
  of lists and numbers open with the right letters in spreadsheet programs, and
  their names hold the date of the download

### Changed

- The German interface says "Absender" instead of "Sender"
- The menu shows the pages of a group as an indented list with a guide line.
  Dossiers are an entry of their own below the overview, and the group of
  events and date polls is called "Dates"
- Menu names that say what they open: "All contacts", "Contact groups",
  "Email campaigns", "Email layouts", "Project design" and, for
  administrators, "Instance statistics". "Account and info" has the parts
  "My account", "Administration" and "Help and info"
- **Lists of people are no longer exported by default.** Participant lists,
  poll results and the ZIP file of a project need `EXPORTS=full`, and each
  download asks what the list is for

### Fixed

- Values in CSV files that start with a tab or a line break can no longer be
  read as a formula
- On the iPhone, forms with long choices, such as a new event or a new email,
  no longer scroll sideways

### Security

- Updated `mint` to 1.12.0, `hpax` to 1.1.1, `decimal` to 3.2.1 and `castore`
  to 1.0.22. They fix published advisories in the HTTP client used for
  outgoing connections and in number handling

## [0.3.15] - 2026-12-12

Based on Keila 0.40.2.

### Fixed

- On phones the open menu takes the whole screen. The page no longer follows
  below it, where the links at the end of the menu looked like a footer in the
  middle of the page
- On phones the "New" button of the start page no longer covers the last entry

## [0.3.14] - 2026-12-12

Based on Keila 0.40.2.

The first release with the changes of 0.3.13, which has no image.

### Fixed

- The release workflow starts again

## [0.3.13] - 2026-12-12

Based on Keila 0.40.2. Tagged only: no image and no release were published,
because the release workflow did not start. Use 0.3.14.

### Added

- The interface can be light or dark. It follows the setting of the device
  until "Dark" or "Light" is picked under "Appearance", in the menu under
  "Account and info" or on the page "Account". The choice is stored in the
  browser. Public pages, emails and their previews do not change
- Administrators see when a newer version of EventLetter is out. The server
  asks GitHub once a day for the releases; no data of the instance is sent.
  `DISABLE_UPDATE_CHECK=true` turns this off
- On tablets the name of the project is shown above the page and leads back to
  the list of projects; the narrow bar shows a short name below each icon
- The button that opens the menu on phones can be reached with the keyboard,
  and Escape closes the menu
- The start page of a project shows the next event with its replies and the
  buttons to remind or to send the invitations, the three usual tasks
  (newsletter, invitation, date poll), a button "New", a few numbers and what
  happened last. Answers to date polls are only counted, without names
- The list of projects shows one card per project with its logo or initial in
  the colour of the project, the number of contacts, the next event and the
  email sent last

### Changed

- The screenshots of the documentation show the new look. `dev/screenshots.sh`
  takes all of them from demo data
- The date poll of the demo data is at full hours and has a clear best date
- The checks that run for each pull request cost less: the Docker image is
  built only for pull requests that change what goes into it and for tags,
  no longer after each merge, and two small checks share one job. The jobs
  can run on a runner of your own through the variable `CI_RUNNER`
- The list of campaigns shows the dossiers of each campaign clearly, with a
  folder symbol; a tap on the name opens the dossier
- A refined dark look as the basis of the new design: calmer surfaces, rounder
  and at least 44 px high buttons, a clear focus ring for keyboard use and
  heavier page titles. The main button of a page is filled with the accent
  colour, with white or dark text, whichever can be read on it; other buttons
  have a neutral border. The side bar is darker than the page and marks the
  current page with a tint and a bar
- The tiles of all areas are below the new start page and have shorter names;
  on phones the menu offers them. The settings of the project are no longer a
  button at the top of this page. The short names in the narrow bar are a
  little larger
- Every list has one filled button for a new entry. Tabs look the same
  everywhere, the project settings list their pages as rows, and titles of
  cards are smaller and bolder
- The page of an event shows its figures larger with the expected number
  marked, and the replies of the participants as coloured labels; on phones
  each participant is a card
- Without an own theme the accent colour is green instead of blue, also on
  reply pages and forms, and the new button shape applies there as well
- A text colour of your own for the accent colour needs a contrast of at least
  4.5:1 when the theme of a project is saved

### Fixed

- A project with its own accent colour now uses it in the interface even when
  the instance sets a dark accent colour

## [0.3.12] - 2026-12-12

Based on Keila 0.40.2.

### Added

- Luxembourgish texts for the assistants. The interface itself cannot be set
  to Luxembourgish yet, so they are not visible until it can
- Dossiers hold events and date polls next to campaigns (ADR 0023). The page
  of a dossier has the tabs "Timeline", "Emails", "Events", "Date polls" and
  "Settings"; the timeline lists the emails and dates of a topic, newest first
- Statistics of a dossier on a tab of their own: open and click rates over the
  first seven days, clicks per link, reply and attendance rates of events,
  participation in date polls, and a comparison of the dossiers on the list of
  dossiers. Only sums and rates

### Changed

- The signature and the footer text of the project settings now also end the
  emails of events and date polls that use no template of their own
- The page "Backups" explains that it only shows the result, that backups are
  restored on the server, and what can be exported and imported in the app

### Fixed

- The interface and the account emails say "EventLetter" where they said
  "Keila", for example on the version page, which now also links to the
  releases
- Three places in the editor scripts clean or escape text more strictly (tags
  in the label of a button, backslashes in an image of the Markdown editor,
  labels of the social icon block), as reported by the code scanning

## [0.3.11] - 2026-12-12

Based on Keila 0.40.2.

### Added

- Assistant for a new email in four steps: start, recipients and sender,
  content in the editor, check (ADR 0022). Every step saves the draft and can
  be opened again; testing and sending stay in the editor. The page "New
  Campaign" links to it
- Assistant for a new event in four steps: what and when, replies,
  invitation, check (ADR 0022). Every step saves the draft; inviting stays on
  the page of the event. The page "New event" links to it

### Changed

- The German interface says "Sender" everywhere for the sender of an email,
  as Keila does

## [0.3.10] - 2026-12-12

Based on Keila 0.40.2.

### Added

- Page "Backups" for administrators (ADR 0020): shows when the last backup
  ran and whether it worked, is too old or failed. It only reads a status
  file and cannot change backups. The new script `ops/backup.sh` makes the
  backup of the database and the uploads and writes that file
- Export of a project as a ZIP file with contacts, emails, events, date polls
  and the lists of participants and results as CSV files; for administrators,
  on the tab "General" of the project settings
- Demo data and a guide to run a demo that resets itself (ADR 0021):
  `Keila.Demo.Seed` creates the project "Example Club" with invented contacts,
  groups, dossiers, emails with opens and clicks, events with replies, a date
  poll and trash entries; `deploy/compose.demo.yaml` and `deploy/demo/reset.sh`
  run it in its own compose project without a route to the Internet;
  [docs/demo.md](docs/demo.md) explains the setup
- Demo mode (`DEMO_MODE`, ADR 0021): no email leaves the instance, pages that
  change accounts, senders, API keys or the project are locked, exports of
  lists of people, the CSV import and uploads of files are locked, and a banner
  shows the time of the next reset and the public demo login
- Settings of a project in tabs (ADR 0019): "General" links the name, the
  theme and the senders; "Texts" sets the language, the footer text and the
  signature of new visual emails. A project in Luxembourgish gets the footer
  sentence in Luxembourgish. Existing emails are not changed
- Project settings, tabs "Sending" (default sender and layout) and
  "Appointments and polls" (time zone and language): new campaigns, events and
  polls start with these values when there is nothing to take over from a
  previous one. Existing campaigns, events and polls are not changed
- Passkeys (WebAuthn) as a second factor next to the authenticator app (ADR
  0014): add them in the two-factor settings with the password and a code, confirm the
  sign-in with fingerprint, face or device PIN instead of a code, and remove
  them again. Wrong passkeys count like wrong codes, and the owner gets an
  email when one is added or removed. Needs a turned-on second factor

### Security

- earmark 1.4.50 fixes EEF-CVE-2026-48591 (stored XSS through unescaped
  attribute values in rendered Markdown). decimal 3.2.0 (EEF-CVE-2026-137152,
  denial of service when parsing a long number) and hpax 1.1.0 (three
  advisories about HTTP/2 header compression, a part of the HTTP client)
  have no fixed release yet

## [0.3.9] - 2026-12-11

Based on Keila 0.40.2.

### Added

- Club blocks in the visual editor: heading, text, button, event box,
  signature and the logo, in the colours, fonts and logo of the theme of the
  project (ADR 0004). A new visual campaign starts with the theme font, the
  button colour and the logo of the project. The values are written into the
  campaign, so it keeps its look when the theme changes later
- The footer text of the visual editor exists in Luxembourgish
  (catalog `editor`); it is used once a language can be set for the texts
  of a project
- Visual email editor (ADR 0017): a new kind of campaign "Visual" is laid
  out by drag and drop with sections, columns, text, images, buttons,
  dividers and spaces. It is saved as MJML and sent like any MJML campaign.
  The editor is loaded only when such a campaign is opened and loads no
  fonts or images from third parties. Every user can switch to the MJML
  code; campaigns written in MJML by hand keep opening in the code editor.
  On a phone a form takes the place of the canvas (fill-in mode)
- Fill-in mode for visual campaigns: a form lists the texts, buttons and
  images of the email in order. Texts have bold, italic, links and lists;
  buttons have a label and an address; images are chosen from the files of
  the project. Parts can be moved, removed and added. The form is the
  default on phones and a view of its own, next to the canvas and the code,
  on larger screens. It writes the same MJML
- A visual campaign ends with a footer that has the unsubscribe link. It
  cannot be removed or moved in the editor, and a campaign without an
  unsubscribe link gets the footer when it is sent. Visual campaigns use
  a default font, so the email does not load a web font
- Text can be inserted at the cursor of the subject, the code editor and
  the text being edited in the visual editor, as a base for placeholder
  buttons
- Guide [Installation on a server with Plesk](docs/installation-plesk.md):
  subdomain, certificate, proxy rule with WebSockets, secure cookie and HSTS,
  `TRUSTED_PROXIES` for the Docker gateway, backup into the Plesk backup and
  email settings

### Changed

- The page footer is one small row: a small logo, the name and four links
  (usage, self-hosting, source code under the AGPL, based on Keila). It
  was three columns with headings and large spacing
- The name is written EventLetter, with a capital L, in the interface, the
  emails, the documentation and the README. Technical names stay as they
  are: the domain, the repository, the image, the header
  `X-Eventletter-Message` and the code. The README names companies and teams
  next to clubs and associations and links the website and the social pages
- CI checks that no image in the repository carries a content credentials
  manifest (C2PA) or metadata that marks the image as machine generated
- The German and French interface says "Gruppen" and "groupes" instead of
  "Segmente" and "segments". Only the wording changes; the API, the URLs
  and the English interface keep "segments"
- The menu is grouped in sections that open and close: Contacts,
  Newsletter, Events and polls, Project, and Account and info. Only the
  section of the current page is open. An entry "Overview" leads to the
  start page of the project
- On a tablet in portrait (640 to 1023 px wide) the menu is a narrow bar of
  icons; a section opens as a panel next to the bar and closes with a tap
  elsewhere or with Escape. From 1024 px the bar is 240 px wide and can be
  collapsed to the icon bar; the choice is remembered in the browser
- The links of the page footer (documentation, source code, based on Keila)
  are in the menu section "Account and info" for signed-in users
- The start page of a project shows every page of the menu as a tile, in
  the same groups: two columns on a phone, three on a tablet, four on a wide
  screen. Tiles show the number of contacts, forms, campaigns, layouts and
  senders, upcoming events and open date polls. Long German words break
  between their parts

### Security

- idna 8.0.0 fixes EEF-CVE-2026-117678. To allow it, swoosh moves from
  1.26 to 1.31 and hackney from 4.9 to 4.12. An invalid recipient address
  still marks the contact as unreachable with the newer Swoosh
- Build tools of the front end: glob, minimatch and postcss-selector-parser
  are updated through overrides. They run only while the scripts and
  styles are built, not in the delivered application

### Fixed

- A sign-in form that stayed open for a long time, for example in a tab on
  a phone, ended in a bare page "Forbidden" when it was sent. The user is now
  sent back to the sign-in page with a note that the session expired
- Users were signed out 24 hours after signing in, even while working. A
  session now lasts as long as it is used: it is extended when less than
  half of its time is left. The sign-in page has a box "Stay signed in on
  this device", checked by default: 14 days (`SESSION_DAYS`) instead of one
  day, and never longer than 30 days after sign-in (`SESSION_MAX_DAYS`).
  The session cookie is kept for 30 days instead of until the browser
  closes. After an expired session, the sign-in page says that the user
  was signed out

## [0.3.8] - 2026-12-11

Based on Keila 0.40.2.

### Added

- Dossiers (ADR 0016): collect campaigns that belong together, for example
  all issues of the club newsletter. A campaign can be in several dossiers.
  The campaign list shows the dossiers of each campaign and can be filtered
  by dossier. Deleting a dossier keeps its campaigns; a campaign in the
  trash keeps its dossiers. A copy of a campaign is in no dossier
- Statistics of a dossier on its page: sent, opened, clicked,
  unsubscribed and failed emails with rates based on the sent emails, rates
  per month and one row per campaign. Campaigns without tracking are left out
  of the open and click rates. Hard bounces and complaints are shown only for
  senders that report them (Amazon SES), otherwise as not available
- Campaign statistics of a project (Newsletter menu and project overview):
  all campaigns sent in the last 30 days, the last 12 months or ever, with
  the same sums and rates. Administrators get the numbers per project for
  the whole instance; that page shows no people
- Administrators can remove the second factor of another user in the user
  management, for someone who lost the phone and the recovery codes. It
  needs the administrator's own password and code; administrators without
  an own second factor are asked to set it up first. The own account cannot
  be reset there, attempts are limited, and the user gets an email
- Brake for wrong passwords: after five wrong passwords for an email
  address, sign-in is paused for five minutes, doubling for further pauses
  up to one hour; behind a trusted proxy also 30 per IP address in 15
  minutes. The owner of the account gets an email when a pause starts.
  The "forgot password" form is slowed down the same way. New setting
  `TRUSTED_PROXIES`
- "What's new" window: after an update, users see the most important
  changes once, with a link to all changes of the release. The page
  "What's new" in the menu lists the notes of all versions. New users and
  new installations get no window

### Changed

- On touch screens, buttons, inputs, tabs and the links of the new pages
  are at least 44 pixels high
- No page is wider than the screen any more, on phones, tablets in both
  orientations and computers: rows of buttons wrap, long titles break, the
  main column next to the menu shrinks, and the tables of users, contacts
  and the trash scroll on their own
- The operator command `Keila.TwoFactor.Release.reset/1` now also ends all
  sessions of the user, and the email to the user says that the
  administrator removed the second factor

## [0.3.7] - 2026-12-11

Based on Keila 0.40.2.

### Added

- Email delivery per participant of events and date polls: waiting, sent,
  failed (refused by the mail server or bounced) or marked by hand. An
  organiser can mark that an email did not arrive and take the mark back,
  after a confirmation; the contact itself stays unchanged. The mark keeps
  who set it, and for events both steps are listed in the change history.
  A filter shows the people whose email did not arrive
- Every email carries the header `X-Eventletter-Message` with the id of its
  message, so that returned emails can be matched later
- SMTP senders: **Check connection** connects to the mail server, sets up
  the encryption and signs in with the values of the form, without sending
  an email or saving. The result names the cause, such as a wrong port or a
  refused password. The saved password is only used when server, port, user
  name and connection security are unchanged; without encryption there is
  no sign-in. Ten checks per user in 15 minutes, ports 25, 465, 587 and 2525
- Trash per project (ADR 0015): deleted contacts, campaigns, event drafts and
  date poll drafts stay there for 30 days, also when they were deleted
  through the API or in a bulk delete. They can be restored under their old
  id or deleted for good, one by one or as a selection. A restored item
  comes back without its history (activity log, sent emails, statistics,
  files); a campaign comes back as a draft. A contact is not restored while
  another contact has the same email address. Senders, API keys, users and
  projects do not go to the trash; the page for deleting a project says so

### Fixed

- Footer: the section headings use the body font instead of the heading font
  of the theme, so they no longer look like links; the links are underlined
  and the spacing is even, also on phones

### Changed

- The event list is an agenda grouped by month, with filters for period
  (upcoming, past, all), type, series, status (also archived events) and a
  search in the title. The filters are part of the address
- The event page has tabs: overview, participants, messages, files and
  history. One main button follows the state of the event (send invitations,
  send update, remind now, attendance); the other actions are in a **More**
  menu. The counters show present people and emails that did not arrive.
  Each tab has its own address; old links still open the page

## [0.3.6] - 2026-12-11

Based on Keila 0.40.2.

### Changed

- The project menu has four groups: contacts, newsletter, events and polls,
  and project. All entries are shown on every page; before, event types,
  event templates, the project settings and the senders only appeared on
  some pages. Instance administration comes before account and sign out,
  and the shared senders are named as such
- The project overview shows its cards in the same four groups, with the
  number of upcoming events and of open date polls. Setup hints appear only
  while a sender or contacts are missing
- Changing the password in the account settings needs the current password
  and, with two-factor sign-in on, a current code or a recovery code. Before,
  an active session alone was enough, so a taken-over session could lock
  out the user. The user gets an email about the change
- API: changing `reply_mode` after the invitations were sent returns a
  validation error (`400`) instead of being ignored. Sending the current
  value is still accepted
- Date polls: the day and time of a date that already has answers can no
  longer be changed, because the answers were given for that time. The form
  says so and suggests adding a new date. Removing and adding dates works as
  before
- Request logs show `[FILTERED]` for passwords, sign-in and recovery codes,
  access codes and link tokens in form fields and URL parameters. The
  two-factor guide says which personal links can appear in access logs

### Added

- Set up a new authenticator entry with the password and a recovery code,
  for a new phone, a lost app or after a change of `SECRET_KEY_BASE` made
  the stored entry unreadable. This also works with `TWO_FACTOR=required`,
  where the second factor cannot be turned off and users had no way back
  without the operator

### Fixed

- Two-factor sign-in: the code step is checked and ended in one database
  transaction. A code step that a parallel request already used starts no
  second session
- Two-factor setup: the key is shown only to the session that entered the
  password and started the setup, and an unfinished setup expires after 15
  minutes. Another session of the same user can no longer see the key or
  finish the setup
- Two-factor setup and new recovery codes lock the user row. Parallel
  requests no longer leave more than ten recovery codes or fail with a
  database error on the first setup
- Two-factor notice emails are queued in the same transaction as the change
  where possible; a notice that cannot be queued is logged
- Reply and answer pages: the form is bound to the person it was shown for.
  If the same browser opened another person's link in the meantime, nothing
  is saved and the page explains why. Before, the older form changed the
  reply of the person from the newer link
- Date polls: only the dates the form showed are saved as "No" when left
  empty. A date added after the page was loaded stays unanswered, and if a
  shown date was moved or deleted, nothing is saved and the page asks to
  check the dates again
- Personal links, reply pages, calendar files and event files stop working
  when the contact is deleted. The link version of its participant rows is
  raised by the database, also for contacts deleted before the update
- Files of a cancelled event can no longer be downloaded through an old link
  or an open reply page; the page already hid them
- Reply pages no longer show the reply buttons after the reply or change
  deadline; they say that the deadline has passed. Before the deadline the
  page names it
- API: an event created with a type that has a reply deadline in hours now
  gets that deadline. Before, it was only set for events created in the
  interface
- Events: changes, cancelling, archiving and sending updates lock the event
  and read it again. A change from an outdated page no longer counts from an
  old version, and a cancelled event can no longer be changed or cancelled a
  second time
- Date polls: fixing the date closes the poll, creates or moves the event
  and queues the emails in one transaction. If a step fails, the poll stays
  as it was. Closing, fixing the date, creating the event and changing the
  dates lock the poll, so two organisers no longer create two events, and
  answers are saved either before the poll is closed or not at all
- Date polls: a form with date rows in an unexpected shape is refused with a
  message instead of an error page
- Calendar files: semicolons in title, place and description are escaped as
  the iCalendar format requires. Before, they were written unescaped

## [0.3.5] - 2026-12-11

Based on Keila 0.40.2.

### Added

- Two-factor sign-in (ADR 0013): every user can turn on a six-digit code
  from an authenticator app as a second step after the password, with ten
  recovery codes. Five wrong codes lock the code step for 15 minutes. Users
  get an email when it is turned on or off, when a recovery code was used
  and when the code step was locked. The secrets are stored encrypted with a
  key derived from `SECRET_KEY_BASE`. Guide in docs/two-factor.md
- `TWO_FACTOR` setting: `optional` (default), `required` (users set up the
  second factor at their next sign-in before they get in) or `off`. See
  docs/configuration.md
- Operator command `Keila.TwoFactor.Release.reset("<email>")` to remove the
  second factor of one account, for example after a lost phone

### Security

- Update Elixir dependencies with published security advisories to fixed
  versions:
  - phoenix 1.7.24 → 1.7.26: EEF-CVE-2026-121807 (memory use when decoding
    socket messages), EEF-CVE-2026-129344 (V1 serializer crash on binary
    payloads), EEF-CVE-2026-128361 (presence key crash)
  - plug 1.20.3 → 1.20.5: EEF-CVE-2026-120287 (multipart length limit)
  - phoenix_live_view 1.1.33 → 1.1.35: EEF-CVE-2026-144442 (XSS through
    `dynamic_tag/1`), EEF-CVE-2026-126334 (`on_mount` hooks skipped when
    joining without a URL)
  - db_connection 2.10.1 → 2.10.3: EEF-CVE-2026-133555
  - ecto 3.14.2 → 3.14.3: EEF-CVE-2026-118391 (query cache growth)
  - nimble_csv 1.3.0 → 1.3.1: EEF-CVE-2026-143855 (slow parsing of rows with
    many quoted fields, relevant for the contact import)
  - ex_aws 2.7.0 → 2.8.3: EEF-CVE-2026-59697, EEF-CVE-2026-59698,
    EEF-CVE-2026-62269, EEF-CVE-2026-120720
  - ex_aws_ses 2.4.1 → 2.5.0: EEF-CVE-2026-65622
- Not yet updated: idna 7.1.0 (EEF-CVE-2026-117678), because hackney
  (`~> 7.1.0`) and swoosh (`< 8.0.0`) do not allow 8.0 yet; earmark 1.4.48
  (EEF-CVE-2026-48591), which is no longer maintained and has no fixed
  version. Both are listed in docs/roadmap.md

## [0.3.4] - 2026-12-11

Based on Keila 0.40.2.

### Added

- REST API for event types and events (ADR 0012): list, show, create and
  update under `/api/v1/event-types` and `/api/v1/events` with the project
  API key. Events are created as drafts and nothing is sent; invitations and
  updates stay in the web interface. Guide in docs/api.md

## [0.3.3] - 2026-12-11

Based on Keila 0.40.2.

### Added

- "Use as new poll" copies a running, closed or archived date poll into a
  new draft with its texts, settings and invitees, without dates and
  answers (ADR 0011, step 4)
- The cards in the list of date polls show the closing time and the best
  date so far, or the chosen date (ADR 0011, step 4)
- Choosing a different date for a date poll tells the people who got the
  old date that it has changed, with a calendar file that moves the entry,
  and moves the draft event made from the poll. Once the event invitation
  went out, the page points to the event instead (ADR 0011, step 4)
- Create a date poll on one page (ADR 0011, step 3): what, dates, and who
  and until when with the segments to invite and a closing time seven days
  ahead; sender, language, time zone, template and signature under "More
  options", taken over from the project's last poll or event
- Date rows without reloading: add, copy and remove rows, one time for all
  rows, the weekday next to each date, warnings for duplicate dates and
  dates in the past, and a series helper ("every Tuesday from …, 4 times,
  19:30"). Without JavaScript the empty rows remain
- "Preview and invite" for date polls: invitation and reminder as on a
  computer and a phone, a test email and a check before sending, then the
  poll starts and the invitations go out with one click

### Changed

- Pull requests in the public repository are reviewed and then taken over
  into the next release, with the contributor named in the changelog,
  instead of being merged directly (CONTRIBUTING.md)
- Publishing a release stops when the public `main` contains changes made
  after the last release, so they are not overwritten
- Questions and ideas go to GitHub Discussions; issues are for bugs. The
  issue chooser links to Discussions
- The README starts with badges for the latest release, the licence and the
  container image, and a short paragraph in German and French
- The list of date polls shows drafts first (ADR 0011, step 4)

### Security

- Update JavaScript packages with known vulnerabilities to fixed versions
  within their existing version ranges: in the editors DOMPurify 3.5.1,
  markdown-it 14.3.3 and prosemirror-view 1.44.3 (with prosemirror-model
  1.25.13); in the build tools cross-spawn 7.1.2, terser 5.51.4,
  postcss-selector-parser 6.1.6, fast-uri 3.1.9, source-map-js 1.3.0 and
  brace-expansion 2.1.8

## [0.3.2] - 2026-12-10

Based on Keila 0.40.2.

### Added

- "Remind now" on an open date poll sends the reminder at once to everyone
  invited who has not answered yet, at most once per person and day
  (ADR 0011, step 2)
- Fix the date of a poll in one step (ADR 0011, step 2): "Choose this date"
  in the results opens a confirmation page with who can come. It closes the
  poll and, as chosen, creates the draft event and tells all invitees the
  date by email with a calendar file (`.ics`) in English, German, French and
  Luxembourgish
- Results grid for date polls (ADR 0011, step 2): dates as columns, people
  as rows with coloured cells, the totals of yes and if need be on top, the
  best date highlighted and the number of people without an answer; sorted
  by date or by agreement, and cards per date on phones
- Organisers can enter the answers of an invited person, for example after a
  phone call. The answers are marked as entered by an organiser in the grid
  and the CSV export; the person gets no email (ADR 0011)
- Optional remark of up to 200 characters with the answers of a date poll,
  seen by the organisers and, when the poll shows names, by the other
  participants. The CSV export has the columns `entered_by_organiser` and
  `remark` (ADR 0011)
- Send a sent campaign to more recipients: choose a segment or enter
  addresses, see who gets it and who is left out, then send the same email
  with its files. Nobody gets it twice, also not under the same address.
  Contacts whose address changed since sending are listed and can get it at
  the new address. The new emails count in the campaign's statistics. Guide
  in docs/campaign-resend.md
- Campaign templates (ADR 0010, part 1): reusable texts kept outside the
  campaign list. A template stores subject, preview text, content, layout,
  sender, segment and settings, and is edited in the campaign editor.
  "New campaign" creates an ordinary draft from it; "Save as template" in the
  campaign editor keeps the current content of a campaign. Guide in
  docs/content-templates.md
- Event templates (ADR 0010, part 2): everything of a recurring meeting except
  the date, including start time, duration, reply mode, deadlines as days
  before and PDF files. "New event" creates a draft event on the chosen date
  with copies of the files; the change history names the template. "Save as
  template" on an event, also after it took place
- PDF files on campaign templates (ADR 0010): up to 5 files and 10 MB, copied
  to every campaign made from the template; "Save as template" and
  "Duplicate" copy the files too
- Layouts without HTML (ADR 0010, part 3): "New layout without HTML" starts
  from the classic layout or an existing one and asks for name, logo,
  header and signature (or the default texts of the content slots), with a
  preview. Classic layouts can carry a logo and a header line above the
  text; both can also be set in the layout editor. Guide in
  docs/content-templates.md
- Create campaign templates from existing drafts (ADR 0010): screen "From
  drafts" with an optional subject prefix to remove and an option to delete
  the drafts, and the same for operators as
  `mix eventletter.templates.from_drafts` (dry run by default)
- The send and schedule dialogs of a campaign warn when a placeholder such
  as `[DATE]` is still in the subject or text
- Easier answer page for date polls (ADR 0011, step 1): dates under month
  headings with day, weekday and time, and three wide coloured buttons for
  yes, if need be and no that work without JavaScript. The page counts the
  dates without a choice; saving stores them as "no". After saving, the page
  shows the person's own answers and until when they can be changed. With
  "show names", a grid shows everyone's answers with the own row first and
  the totals (on phones: names per date on demand)
- Date poll emails (ADR 0007, step 3): "Send invitation" on an open poll
  invites everyone not invited yet, and one reminder goes 48 hours before
  closing to everyone without an answer (can be switched off per poll). The
  emails come in English, German, French and Luxembourgish, with the layout,
  template, signature and outbox of event emails
- CSV export of date poll results for admins, with the answer per person
  and date and the totals, and a step-by-step guide in docs/polls.md
  (ADR 0007, step 3)
- Email preview for events (ADR 0009): the invitation, update and reminder
  are shown as they will be sent, at desktop or phone width, for the first
  invited contact. "Send test email to me" sends the selected email with the
  event's files to the signed-in organiser only; its reply link does not work
  and no reply or outbox entry changes
- Check before sending invitations and updates (ADR 0009): number of
  recipients, sample names, segments, sender, language, date with weekday,
  and checks for sender, start, deadlines and a mentioned but missing
  attachment. Blocking points stop the sending, warnings need a confirmation,
  and earlier sendings of the same email are shown. The segments used to add
  invitees are kept in the change history
- The counters on the event page filter the participant list by reply, a
  search field filters it by name or email, and the row actions are in a
  "More" menu (ADR 0009)
- "Remind now" on the event page sends the reminder to everyone without a
  reply after the check with the number of people; nobody is reminded by hand
  twice on the same day, and the sending is listed in the change history
  (ADR 0009)
- Messages to participants (ADR 0009): subject, text and an optional PDF to
  everyone who is coming, everyone without a reply, everyone who has not
  declined, or everyone who declined, with the number of people, a preview
  and a test email before sending. Messages go through the event outbox and
  are listed in the change history with group and number of people
- API endpoint `POST /api/v1/campaigns/:id/actions/clone` (ADR 0010): copies
  a campaign with its PDF files as a draft; `subject`, `segment_id` and
  `sender_id` can be set for the copy

### Removed

- The switch `POLLS_ENABLED`: date polls are complete and shown on every
  instance. The variable can be removed from `.env`; it is ignored

### Changed

- README and docs/features.md describe EventLetter first: the EventLetter
  logo, what it does for clubs, a comparison with Keila feature by feature,
  and for each addition the problem it solves in a club, what EventLetter
  does about it and a screenshot, and Keila
  credited in its own "Based on Keila" section. The feature list separates
  what comes from Keila 0.40.2 from what EventLetter adds
- The answer page of date polls asks people not to forward their personal
  link instead of warning that others could answer with it (ADR 0011)
- Keila's email templates are called "Layouts" in the interface (menu,
  headings and the layout field of campaigns), so they are not mixed up with
  the reusable campaign and event templates (ADR 0010)
- Luxembourgish texts use the forms "Mäer", "Äech" and "Däer" for "we" and
  "you"; the poll texts follow the n-rule of spellchecker.lu
- The release workflow stops when the image of a version already exists, so a
  released version is never rebuilt
- Dependabot opens no version update pull requests; security updates are not
  affected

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

- New default logo: the EventLetter mark, a tile with an envelope flap and two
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
  is now "EventLetter"; the footer credits Keila
- Replaced the Keila logo, favicon and social preview image with a placeholder
  EventLetter mark
- Version numbering restarts at 0.1.0 for EventLetter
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

[Unreleased]: https://github.com/TS-LU/eventletter/compare/v0.11.0...main
[0.11.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.11.0
[0.10.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.10.0
[0.9.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.9.0
[0.8.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.8.0
[0.7.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.7.0
[0.6.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.6.0
[0.5.8]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.8
[0.5.7]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.7
[0.5.6]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.6
[0.5.5]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.5
[0.5.4]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.4
[0.5.3]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.3
[0.5.2]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.2
[0.5.1]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.1
[0.5.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.5.0
[0.4.6]: https://github.com/TS-LU/eventletter/releases/tag/v0.4.6
[0.4.5]: https://github.com/TS-LU/eventletter/releases/tag/v0.4.5
[0.4.4]: https://github.com/TS-LU/eventletter/releases/tag/v0.4.4
[0.4.3]: https://github.com/TS-LU/eventletter/releases/tag/v0.4.3
[0.4.2]: https://github.com/TS-LU/eventletter/releases/tag/v0.4.2
[0.4.1]: https://github.com/TS-LU/eventletter/releases/tag/v0.4.1
[0.4.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.4.0
[0.3.18]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.18
[0.3.17]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.17
[0.3.16]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.16
[0.3.15]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.15
[0.3.14]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.14
[0.3.13]: https://github.com/TS-LU/eventletter/tree/v0.3.13
[0.3.12]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.12
[0.3.11]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.11
[0.3.10]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.10
[0.3.9]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.9
[0.3.8]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.8
[0.3.7]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.7
[0.3.6]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.6
[0.3.5]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.5
[0.3.4]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.4
[0.3.3]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.3
[0.3.2]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.2
[0.3.1]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.1
[0.3.0]: https://github.com/TS-LU/eventletter/releases/tag/v0.3.0
[0.2.1]: https://github.com/TS-LU/eventletter/releases/tag/v0.2.1
