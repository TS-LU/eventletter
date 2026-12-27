# Features and status

This page describes what EventLetter is, which features it has today and which
are planned. It is updated with every release.

Status legend: **Available** = in the current code, **In progress** = being
built for the next release, **Planned** = accepted for a later milestone,
**Idea** = possible, not decided.

## What EventLetter is

EventLetter is a self-hosted tool for clubs, associations, local groups and
other volunteer organisations. It brings together what small organisations usually handle with separate
tools or by hand:

1. **Events with invitations and replies**: monthly meetings, general
   assemblies, receptions, trips, with reminders and an attendance list
2. **Date polls** to find the date before the invitation goes out
3. **Newsletters** to members and subscribers, with reusable templates and
   PDF files

Organisers work in one interface, with one login and one list of contacts.
Invited people reply through a personal link in their email; they do not need
an account.

## What EventLetter adds to Keila

Keila is a newsletter tool: write a campaign, choose a segment, send it.
A club needs more than that. It invites members to meetings and wants to
know who comes, looks for a date that suits most people, and sends the
same kinds of emails every month. EventLetter adds exactly this, on top of
Keila's newsletter features.

| | Keila | EventLetter |
|---|:---:|:---:|
| Newsletters: campaign editors, email templates, contacts, segments, sign-up forms, senders, scheduling, archive, REST API | ✓ | ✓ |
| [Start page built around tasks](#a-start-page-built-around-your-tasks), light or dark | – | ✓ |
| [Events with replies](#events-with-replies), reminders, entry code and attendance list | – | ✓ |
| [Date polls](#date-polls) with personal links and a results grid | – | ✓ |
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
| [All screens in German, French and Luxembourgish](#languages) (Keila: its own screens only, no Luxembourgish) | partly | ✓ |
| [Logo, colours, fonts and name from the configuration](#your-own-look) | – | ✓ |

### A start page built around your tasks

**The usual way:** a tool greets you with menus and tables, and you search
for what to do next.

**With EventLetter:** the start page of a project shows the next event with
its replies, the three usual tasks and what happened last. On the day of an
event it comes first, with **Record attendance** and the other events of the
day. The interface is light or dark as your device is set, until you choose
yourself.

![Start page of a project with the next event, three tasks and the latest activity](images/start.png)

| | |
|---|---|
| ![The same start page in the light appearance](images/start-light.png) | <img src="images/start-phone.png" alt="Start page on a phone" width="240"> |
| Light appearance | On a phone |

### Events with replies

**The usual way:** you invite to the monthly meeting or the general assembly
by email and then count answers from replies, calls and chat messages.
Until the evening itself nobody knows how many chairs are needed.

**With EventLetter:** every member gets a personal link and replies with one
click, without an account. You see at once who comes, who does not and who
has not answered yet. Reminders go out on their own, the entry code of the
room travels with the invitation, and on the day you print the attendance
list.

![Event page with the replies of the invited members](images/event.png)

| | |
|---|---|
| <img src="images/reply.png" alt="Reply page on a phone" width="300"> | ![Attendance list for the day](images/attendance.png) |
| Reply page on a phone | Attendance list for the day |

Guide: [events.md](events.md). Reply modes: opt-in, opt-out (planned unless declined), explicit reply with an optional "maybe", and information only. Replies can be changed until a deadline, and every change is kept in the history. Next to the choice and on the check before sending, a short text says what the chosen mode means; for opt-out it names the number of people who are planned.

### Date polls

**The usual way:** finding a date for the summer party means long email
chains, and in the end someone still counts the answers by hand.

**With EventLetter:** you propose a few dates, members tick yes, if need be
or no on their phone, again without an account. The best date is
highlighted in one grid. Fix it with one click: everyone gets the date with
a calendar entry, and the event is already prepared. If the people are not in
your contacts, the poll can be open: everybody with the link answers with a
name or initials, only the organisers see the single answers, and they are
deleted after the poll.

| | |
|---|---|
| <img src="images/poll-answer.png" alt="Answer page of a date poll on a phone" width="300"> | ![Results grid of a date poll](images/poll-results.png) |
| Answer page on a phone | Results grid for organisers |

The same invitations and personal links also carry votes, choices and helper
lists.

Guide: [polls.md](polls.md). Design: [ADR 0007](adr/0007-date-polls.md),
[ADR 0011](adr/0011-easier-date-polls.md) and
[ADR 0029](adr/0029-votes-choices-and-helper-lists.md).

### Campaign and event templates

**The usual way:** the same emails come back every year: the monthly
newsletter, the invitation to the general assembly with its agenda. Each
time someone searches last year's email and copies it by hand.

**With EventLetter:** keep these emails as templates, with their PDF files.
A new campaign starts from a template with one click, and a meeting template
only asks for the date.

![Campaign templates of a club](images/templates.png)

Guide: [content-templates.md](content-templates.md). Design: [ADR 0010](adr/0010-content-templates.md).

### Layouts without HTML

**The usual way:** the board changes every few years, and the new secretary
cannot change the email design because it is written in HTML.

**With EventLetter:** header, logo and signature are set in a simple form
with a live preview. No HTML needed.

![New layout without HTML](images/layout.png)

Guide: [content-templates.md](content-templates.md). Keila's email templates are called layouts so they are not mixed up with the content templates.

### Events and polls in the newsletter

**The usual way:** the date of the general assembly and the question about the
summer party are typed into the newsletter again, and `Dear ,` reaches those
whose first name is missing.

**With EventLetter:** **Insert an event** or **Insert a poll** adds it as
finished text, and buttons under the subject put in the first name, the full
name or the email address. If an event or poll changes afterwards, EventLetter
says so before the newsletter is sent.

Guides: [placeholders](content-templates.md#placeholders-for-the-contact), [events](events.md#event-in-a-newsletter) and [polls](polls.md#poll-in-a-newsletter) in a newsletter.

### PDF attachments

**The usual way:** the agenda, the minutes or the registration form have to be
sent separately or put somewhere online.

**With EventLetter:** attach the PDF files to the campaign or the invitation.
They can also be shown in the online archive, and you can always see which
files an email was sent with.

![Campaign with PDF attachments](images/attachments.png)

Guide: [campaign-attachments.md](campaign-attachments.md).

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

![Email preview with test email](images/email-preview.png)

Test emails carry "[Test]" in the subject and a reply link that does not work, so nobody's reply changes by accident.

### Send to more recipients

**The usual way:** new members join a week after the newsletter went out, and
they miss it.

**With EventLetter:** send the same newsletter to them later with one click.
Nobody gets it twice.

![Send a campaign to more recipients](images/resend.png)

Guide: [campaign-resend.md](campaign-resend.md). It sends to a further segment or to single addresses and points out contacts whose address changed since.

### Copy a campaign through the API

**The usual way:** a welcome email for each new member is written again and
again.

**With EventLetter:** the membership tool can copy an existing campaign with
its files and send it to the new member on its own.

```sh
curl -X POST https://news.example.org/api/v1/campaigns/<id>/actions/clone \
  -H "Authorization: Bearer <project API key>" \
  -H "Content-Type: application/json" \
  -d '{"data": {"subject": "Welcome to the club", "segment_id": "<segment>"}}'
```

The copy is a draft with the same files; it is sent with `actions/send` or `actions/schedule` as usual. See [campaign-attachments.md](campaign-attachments.md).

### Two-factor sign-in and passkeys

**The usual way:** board members reuse passwords, and whoever knows one can
read the member list and write to every member.

**With EventLetter:** each user can turn on a second step at sign-in: a
six-digit code from an authenticator app or a passkey (fingerprint, face or
device PIN), with recovery codes for a lost phone that can be saved as a PDF. A passkey that the device
stores can also sign in on its own, without email address and password. Wrong codes lock the step for a while, and the user gets an email
when the second factor is turned on or off. Changing the password needs the
current password and a code. After a lost phone or a key change on the server,
users set up a new app entry with the password and a recovery code.
After five wrong passwords, sign-in pauses for a few minutes and the owner
gets an email. Whoever lost both can ask an administrator, who removes the second factor
in the user management after confirming with their own password and code.

Guide: [two-factor.md](two-factor.md). Design: [ADR 0013](adr/0013-two-factor-sign-in.md), passkeys: [ADR 0014](adr/0014-passkeys.md) and [ADR 0039](adr/0039-sign-in-with-a-passkey-alone.md).

### Languages

**The usual way:** members speak Luxembourgish, German or French, and not all
board members are at ease with English screens.

**With EventLetter:** every screen is in English, German, French and
Luxembourgish, and so are the pages and emails members see. Members can choose
Luxembourgish as the language of their account. Only the visual email editor
and its fill-in view stay in English for Luxembourgish, and the notes about a
new version appear in German.

New texts come in English, German, French and Luxembourgish, and a check in CI reports missing ones. Luxembourgish texts follow the official spelling; corrections are welcome.

### Your own look

**The usual way:** emails and pages from an outside tool look foreign, and
members do not recognise their club.

**With EventLetter:** logo, colour, fonts and name are your club's, in the
menu, on the reply pages and in the emails.

![Theme settings with preview](images/theme.png)

Set in the instance configuration (`THEME_*` variables) or per project. See [theming.md](theming.md); all variables are listed in [configuration.md](configuration.md).

## Who it is for

- Organisations with a few organisers and tens to a few thousand contacts
- Organisers with very different IT skills: the main screens stay simple,
  advanced settings are folded away
- Organisations that want to keep member data on their own server, for example
  for data protection reasons

## What it is not

- Not a membership database or CRM: contacts are imported from the
  organisation's own member list
- Not a ticket shop: no payments
- No tracking of individual readers in the emails it sends, no profiling.
  Clicks can be counted per link without knowing who, off unless chosen
  ([ADR 0035](adr/0035-measuring-newsletters.md))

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
| Capacity limit, guests, waiting list with automatic move-up | 0.4.1 | Available |
| Public registration page with confirmation by email | 0.4.1 | Available |
| Privacy by default for the open registration: controller named first, explicit consent for special purposes with withdrawal, deletion after a retention period | 0.4.1 | Available |
| Meeting point and external organiser of an event | 0.4.1 | Available |
| Own questions per event and names of guests, health information only with consent | 0.11.0 | Available |
| Link to an online meeting on an event, in the emails and the calendar file | 0.6.0 | Available |
| Important notes before the start for the first administrator (read to the end, acknowledged once, no terms of use) and optional terms of use of the operator at the registration of an account | 0.4.1 | Available |
| Event block in newsletters: insert an upcoming event as text with a button, with a note before sending when the event has changed | 0.7.0 | Available |
| Event form in sections, with links to each of them and the sections to check after a failed save | 0.7.0 | Available |
| A short text next to the reply mode says who counts, also on the check before sending | 0.7.0 | Available |
| On the day of an event the start page leads to the attendance list; the list filters the people still to record | 0.7.0 | Available |
| REST API for event types and events (list, create, update), see [api.md](api.md) | 0.3.4 | Available |
| Calendar file (ICS) attached to the emails of an event: invitation, update, reminder, confirmation and cancellation | 0.7.0 | Available |
| Protected calendar feed per organisation | later | Idea, see [Nextcloud](roadmap.md#nextcloud-integration-later) |
| XLSX export of the participant list | 0.3.16 | Available |
| Event templates with date picker, "Save as template" on an event (ADR 0010) | 0.3.2 | Available |

## Polls

| Feature | Version | Status |
|---|---|---|
| Polls with up to 20 proposed dates, answers yes, if need be or no | 0.3.0 | Available |
| Personal signed answer links, optional names, anonymous polls | 0.3.0 | Available |
| Organiser screens: create, edit, invite segments, results, close the poll | 0.3.1 | Available |
| Create the event from the chosen date with the same invitees | 0.3.1 | Available |
| Invitation and reminder emails in four languages, CSV export, user guide | 0.3.2 | Available |
| Answer page with large buttons, month headings, own answers after saving, grid of names; dates without a choice count as no (ADR 0011, step 1) | 0.3.2 | Available |
| Results grid sorted by date or agreement, answers entered by organisers, remarks (ADR 0011, step 2) | 0.3.2 | Available |
| "Remind now" and fixing the date in one step with an email to all invitees (ADR 0011, step 2) | 0.3.2 | Available |
| Creating a poll on one page with series helper, preview and send check (ADR 0011, step 3) | 0.3.3 | Available |
| "Use as new poll" with the same texts, settings and invitees (ADR 0011, step 4) | 0.3.3 | Available |
| Poll cards with answers, closing time and best date so far; drafts first (ADR 0011, step 4) | 0.3.3 | Available |
| Choosing a different date informs the invitees again or points to the event (ADR 0011, step 4) | 0.3.3 | Available |
| Votes (yes, no, abstain) and choices with single or multiple answers | 0.4.0 | Available |
| A number of places per option, results hidden until closing | 0.4.0 | Available |
| Helper lists with shifts, reminder on the day before, print list, link to an event | 0.4.0 | Available |
| Time zone named on the answer page and in the emails of date polls | 0.5.7 | Available |
| Anonymous polls: counts only after closing and from three answers per option, no limit of places, answers stored without time or order | 0.5.8 | Available |
| Link to an online meeting on a poll, in the emails and the calendar file | 0.6.0 | Available |
| Email to the responsible members about new answers, per poll, at most once an hour | 0.6.0 | Available |
| "If need be" can be switched off per date poll | 0.6.0 | Available |
| Progress on the answer page ("3 of 8 dates answered") and why a date is the best | 0.6.0 | Available |
| Open date poll without a contact: one link to pass on, a personal link for each answer, email messages for those who ask, numbers for others only after the end and from five answers, automatic deletion | 0.7.0 | Available |
| Invited people compare a date poll with their own calendar through its subscription address, with consent, nothing stored; off until the operator switches it on | 0.7.0 | Available |
| Poll block in newsletters: insert a running or drafted poll as text, without a personal link, with a note before sending when the poll has changed | 0.7.0 | Available |
| Names and answers of polls are deleted after a period per project, 12 months in new projects; the numbers stay | 0.7.0 | Available |
| Delete closed and archived polls, with their answers, into the trash | 0.7.0 | Available |
| Change history of a poll: what organisers did and when, nothing about answers, kept for 12 months | 0.7.0 | Available |

## Newsletters

### From Keila (0.40.2)

These come unchanged from Keila.

| Feature | Status |
|---|---|
| Campaigns with block editor, Markdown and MJML | Available |
| Email templates with styles (called "layouts" in EventLetter) | Available |
| Copy a campaign in the interface | Available |
| Contacts with custom data, import and export (CSV) | Available |
| Segments (filtered contact groups) | Available |
| Sign-up forms with double opt-in, captcha support | Available |
| Unsubscribe links in every message | Available |
| Scheduled sending, sending limits per sender | Available |
| Senders: SMTP, Amazon SES, Sendgrid, Mailgun, Postmark | Available |
| Event list as an agenda by month with filters for period, type, series, status and title | 0.3.7, Available |
| Event page in tabs (overview, participants, messages, files, history) with one main action per state | 0.3.7, Available |
| Connection check for SMTP senders: connect, encryption and sign-in without sending an email | 0.3.7, Available |
| Public campaign archive | Available |
| REST API for contacts, campaigns (send, schedule), segments, senders, forms | Available |
| Interface in English, German, French, Spanish, Italian, Hungarian and further languages for Keila's own screens | Available |

### Added by EventLetter

| Feature | Status |
|---|---|
| Contact list: notice for a search without hits, way back from a contact to the same search | 0.5.7, Available |
| PDF attachments for campaigns, also on the archive page with optional download | Available |
| Segment and number of recipients in the campaign list | Available |
| Send a sent campaign to more recipients, without duplicates, with a hint on changed addresses | Available |
| Campaign templates: reusable texts and files outside the campaign list, new campaign from a template, "Save as template" | Available |
| Layouts without HTML: header, logo and signature in a form with a live preview | Available |
| API endpoint to copy a campaign with its files (`actions/clone`) | Available |
| Clicks per link counted without knowing who clicked, no pixel, off unless chosen | 0.4.4, Available |
| Opens and clicks per person removed after 90 days (7 to 365), the numbers stay | 0.4.5, Available |
| API keys with rights (read, write, send) that expire after 90 days | 0.4.3, Available |
| A command that sets up the first project and its responsible person, without open registration | 0.4.3, Available |
| Two-factor sign-in with an authenticator app and recovery codes, optional per user | 0.3.5, Available |
| Recovery codes as a PDF download on the page that shows them | 0.7.0, Available |
| Administrators remove the second factor of a user who lost the phone, with their own password and code | 0.3.8, Available |
| Brake for wrong passwords: pauses sign-in after five wrong passwords, longer when it goes on, with an email to the owner | 0.3.8, Available |
| Email delivery per participant of events and date polls (waiting, sent, failed, marked by hand) with a filter; message id header in every email | 0.3.7, Available |
| Trash: deleted contacts, campaigns, event drafts and date poll drafts can be restored for 30 days, also after a delete through the API | 0.3.7, Available |
| Menu and project overview in four groups (contacts, newsletter, events and polls, project), all entries on every page; overview with the number of upcoming events and open date polls | 0.3.6, Available |
| Dossiers: collect campaigns that belong together, a campaign can be in several dossiers, filter and labels in the campaign list | 0.3.8, Available |
| Statistics per dossier: sums, rates, rates per month, one row per campaign | 0.3.8, Available |
| Statistics per project and, for administrators, across all projects (numbers only) | 0.3.8, Available |
| "What's new" window after an update and a page with the notes of all versions | 0.3.8, Available |
| Visual email editor: new campaigns laid out by drag and drop (sections, columns, text, images, buttons), saved as MJML; switch to the MJML code view; MJML written by hand stays in the code editor | 0.3.9, Available |
| Club blocks (heading, text, button, event box, signature, logo) in the colours, fonts and logo of the theme in the visual editor | 0.3.9, Available |
| Images of the visual editor go to the file storage | Planned |
| Fill-in mode for writing campaigns on a phone: a form with the texts (bold, italic, link, list), buttons and images of the email, in order; parts can be moved, removed and added (moving swaps a part with its neighbour, also across columns); texts with other formatting than bold, italic, links and lists stay in the code view; the default on phones, a view of its own on larger screens | 0.3.9, Available |
| Fill-in mode: phone preview and test email from the form page, photo upload (the file chooser of the phone offers the camera) | 0.3.9, Available |
| Passkeys (WebAuthn) as a second factor next to the authenticator app | 0.3.10, Available |
| Page "Backups" (last run, status) and project export as a ZIP file (administrators) | 0.3.10, Available |
| Download of the latest backup, encrypted with your public key, from the page "Backups" (administrators, password and code again, warning, hourly limit, log and email to every administrator), ADR 0024 | 0.7.0, Available |
| "Groups" instead of "Segments" in the German and French interface | 0.3.9, Available |
| A hint on new contact groups and on groups without a rule that they contain all contacts, with their number | 0.5.7, Available |
| Menu in groups that open and close, shorter on a phone, icon bar on a tablet in portrait, bar that can be collapsed on a computer; footer links under "Account and info" | 0.3.9, Available |
| Tile overview as the start page of the project, built from the same list as the menu, with numbers where the page already counts them | 0.3.9, Available |
| Dossiers chosen or created in the forms of emails, events and date polls | 0.3.16, Available |
| Pages of a menu group as an indented list, dossiers as an entry of their own, rows of at least 44 px on every screen | 0.3.16, Available |
| Sessions are extended while they are used; "Stay signed in on this device" at sign-in (14 days, at most 30) and a notice after an expired session | 0.3.9, Available |
| Demo mode (`DEMO_MODE`): fixed demo login, account and sender settings locked, no email is sent at all, seed with invented club data, guide to run a demo that resets itself | 0.3.10, Available |
| Project settings, tabs "Sending" (default sender and layout for the first campaign and for events and polls without a sender) and "Appointments and polls" (time zone and language of new events and polls) | 0.3.10, Available |
| Project settings: default reply address, language of new contacts, reply deadline and reminders | Idea |
| Assistant for a new email: steps with a progress bar, back at any time, draft saved after each step, "All options" for the full editor | 0.3.11, Available |
| Assistant for a new event, in the same way | 0.3.11, Available |
| Project settings in tabs (page with the links to the settings of a project); tab "Texts": language, footer text and signature for new visual emails | 0.3.10, Available |
| Signature and footer text of the project also at the end of the emails of events and date polls | 0.3.12, Available |
| Project settings: days in the trash and level of exports, never looser than the instance allows | 0.3.16, Available |
| Dossiers with events and date polls, timeline of a topic, tabs per kind | 0.3.12, Available |
| More statistics: clicks per link, seven-day course, reply and attendance rates, participation in date polls, comparison per dossier | 0.3.12, Available; since 0.4.3 new emails measure no clicks, since 0.4.4 a project can count clicks without knowing who clicked |
| Clicks per link counted without knowing who clicked, per project, off unless chosen, only from five recipients | 0.4.4, Available |
| The timed jobs of an instance can be shifted (`CRON_OFFSET_MINUTES`) | 0.4.4, Available |
| Who opened or clicked is stored for a limited time per project (90 days unless chosen otherwise, 7 to 365), then reduced to numbers | 0.4.5, Available |
| Emails that a mail server refuses for the moment are tried again over about a day | 0.4.5, Available |
| Keys of the whole instance for monitoring and operation, with rights, an end, revocation and a history, off unless switched on | 0.4.5, Available |
| Health checks, state and numbers of the instance, also in the Prometheus format, without personal data | 0.4.5, Available |
| Sending of the whole instance can be held and released, also at every start (`SENDING_START_HELD`) | 0.4.5, Available |
| Maintenance mode with a page for visitors and resting job queues | 0.4.5, Available |
| New look with a start page of the project built around tasks (next event, main actions, recent activity), light or dark, on phone, tablet and computer | 0.3.14, Available |
| Update check against the releases of EventLetter on GitHub (notice for administrators and page "System info"), made by the server once a day and can be turned off | 0.3.14, Available |
| Archive as PDF for emails, events, date polls and dossiers, with attached PDF files, without names of recipients | 0.3.16, Available |
| Numbers of emails, events, date polls, dossiers and campaign statistics as XLSX and CSV, without names; lists of participants and results also as XLSX | 0.3.16, Available |
| Privacy settings for exports per instance and project (off, numbers only, with lists of people), safe by default; loosening them needs a confirmation and is logged | 0.3.16, Available |
| Roles per project (responsible, editing, helping, reading) | 0.3.18, Available |
| Simple placeholders for emails (`%Vorname%`, `%Name%`, `%E-Mail%` and the same in French, English and Luxembourgish) with buttons for the subject line and every editor, and a warning about unknown placeholders before sending | 0.7.0, Available |
| Overview before a campaign is sent or scheduled: sender, recipients and who is left out, subject, content, attachments and time; nothing is sent if one of them changed meanwhile | 0.7.0, Available |
| Choice polls, yes/no/abstain votes, limit per option, hidden results until closing | 0.4.0, Available |
| Helper lists: tasks or shifts with places, sign-up by personal link | 0.4.0, Available |
| Automatic export of archive PDFs to Nextcloud | Later, frozen |
| Reading returned emails (bounces) from a mailbox through IMAP and marking them; off unless configured ([configuration](configuration.md#returned-emails)) | 0.9.0, Available |
| Read access for AI assistants through MCP: events, campaigns, groups and polls with numbers, without lists of people, after signing in (OAuth) or with an API key; off unless configured ([AI assistants](ai-assistants.md)) | 0.10.0, Available |
| Names, replies and poll answers for AI assistants, off unless the operator and the project switch it on; locked for organisations with a special purpose; each retrieval is logged ([conditions](ai-assistants.md#names-and-answers)) | 0.10.0, Available |
| Sign-in with a passkey alone, without email address and password; password and code keep working (ADR 0039) | 0.7.0, Available |
| Search in a project across titles and places of events, titles of polls and subjects of email campaigns; results link only to pages the role may open, deleted items are not found (ADR 0040) | 0.7.0, Available |
| Preview, test email and check before sending for event emails | Available |
| All screens in English, German, French and Luxembourgish (the visual email editor in English for Luxembourgish) | Available |
| Logo, colours, fonts and name per instance (`THEME_*`) and per project | Available |

## Interface languages

| Language | Status |
|---|---|
| English | Available |
| German, French | Available |
| Luxembourgish for reply pages and event emails | Available |
| Luxembourgish as a chosen language of the interface (account setting) | Available |
| Luxembourgish in the visual email editor and its fill-in view | Planned |
| Further languages from Keila (Spanish, Italian, Hungarian and others) | Available for Keila screens |

## Project and operations

| Feature | Status |
|---|---|
| Docker image `ghcr.io/ts-lu/eventletter` with SBOM and provenance, built on release tags | Available |
| Installation on Proxmox VE with one command (LXC with Docker Compose) | 0.8.0, Available |
| Compose file and guides for a Synology or QNAP NAS (Intel, AMD or 64-bit ARM; not tested on a device) | 0.8.0, Available; ARM after 0.10.0 |
| EventLetter name and mark, source code link on every page, one page "Licence and notices" under "Account and info" with the copyright notices | Available |
| Compose example with PostgreSQL, Mailpit override for test instances | Available |
| Set up the first project, its responsible person and an SMTP sender from the command line | Available |
| Guides: installation, configuration, Plesk, upgrading, backup, tips, troubleshooting | Available |
| Theming: logo, colours, fonts and name per instance and per project | Available |
| Further addresses for the interface, such as an IP address or a name in a VPN (`URL_ADDITIONAL_ORIGINS`), and a message at an address that is not allowed | 0.8.0, Available |
| Addresses with a random key for new forms, archive pages and event registrations; earlier addresses keep working and can be replaced per entry ([details](public-addresses.md)) | 0.8.0, Available |
| A limit of 60 public form submissions per visitor and hour, behind a trusted reverse proxy | 0.8.0, Available |
| Luxembourgish for a browser that asks for it first | 0.8.0, Available |
| The API returns the address of a form in `public_url` | 0.8.0, Available |
| `MANAGED_SERVICE` for instances run for somebody else: the notes before the start address the person who manages the instance | 0.8.0, Available |
| CI: compile, format and tests on every pull request; Docker build for pull requests that change how the image is built, after merges that change what goes into it, and for every tag | Available |
| Monthly check for new Keila releases | Available |
| Nextcloud integration (files, calendar, contacts, login) | Later, frozen, see [roadmap](roadmap.md#nextcloud-integration-later) |
| Upgrade path from an existing Keila installation | Planned (1.0.0) |

## Based on Keila

EventLetter is built on [Keila](https://github.com/pentacent/keila), the open
source newsletter tool by Pentacent. The newsletter basics (campaign editors,
contacts, segments, forms, senders, archive and API) come from Keila.
EventLetter keeps close to it so that Keila's improvements and security fixes
can be taken over; see [upstream.md](upstream.md).

## How decisions are made

Larger technical decisions are written down as
[architecture decision records](adr/README.md) before code is written.
The milestones are listed in the [roadmap](roadmap.md), the released changes in
the [changelog](../CHANGELOG.md). Ideas and wishes are welcome as
[issues](https://github.com/TS-LU/eventletter/issues).
