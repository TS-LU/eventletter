# What you remain responsible for

EventLetter is software. Whoever runs an instance decides why and how personal
data are processed in it and is usually the controller for these data. In the
European Union that is the person or organisation named in the General Data
Protection Regulation (GDPR), Article 4 (7). The people who wrote the software
are not. EventLetter makes the careful way the default, but it cannot take
these duties from you.

This page is a list for orientation. It is not legal advice, and what applies
to you depends on your organisation and your country. The texts of the privacy
notices in EventLetter are not legal advice either; have them checked for your
organisation before you open a public registration.
EventLetter makes no claim that an instance complies with the GDPR, and no
authority has approved the software.

## Typical duties of an operator

- **Record of processing activities** (Article 30). Write down which data you
  process, why, who receives them and when they are deleted. The settings under
  **Privacy** and the contact groups help you to fill it in.
- **Contracts with processors** (Article 28). The hosting of the server and the
  service that sends your emails process data for you. You need a contract
  with each of them.
- **Assessment of the risks** (Article 35) where your processing needs one, for
  example because you process special categories of data on a large scale.
- **Your own privacy policy and information to participants** (Articles 13 and
  14). The public registration names the controller and links your policy. Enter
  both under **Settings**, **Privacy** of the project.
- **Security of the server** (Article 32): updates, backups, access rights,
  encryption and a plan for a data breach.
- **Log of backup downloads.** If you offer the
  [download of the backup](backup.md#download-in-the-browser), the log keeps
  the email address of the account, the time and the result for 12 months, also
  after the account is deleted.
- **Outside the European Union.** If you offer events to people in the Union,
  the GDPR may apply to you as well (Article 3 (2)), and you may have to name a
  representative in the Union (Article 27).

## Open date polls

Anyone with the link of an [open date poll](polls.md#open-date-polls) can answer,
without being a contact. EventLetter rests this on legitimate interest
(Article 6 (1) (f) GDPR) and shows a privacy notice with your name and contact.
These things stay with you:

- **Weigh the interests before the first poll** and keep the result. A template
  to adapt:
  1. *Interest.* The organisation wants to find a common date with members,
     interested people or partners without first recording all of them as
     contacts.
  2. *Necessity.* Needed are a freely chosen name or initials, so that answers
     can be told apart, and the answers for the dates. An email address only if
     the person wants it. No free text and no public individual answers.
  3. *Balancing.* Taking part is voluntary and expected by somebody who opens a
     poll link (recital 47). The risk is low: only organisers see the individual
     answers, they are deleted 30 days after the end, and there is no newsletter
     and no tracking. Not suitable when taking part allows conclusions about
     sensitive matters, when it is in effect obligatory (employees, dependency)
     or for children without an assessment of their own.
  4. *Protection against misuse.* The form has to be safe. A keyed value of the
     IP address is kept for about 24 hours and is not linked to answers.
- **Record of processing activities** (Article 30): add the open polls with the
  data (name or initials, answers, optional email address), the recipients and
  the deletion times of the notice.
- **Children.** Think twice before you pass a link to a group with children and
  assess it on its own.
- **Providers.** The notice names "service providers (hosting, email delivery)"
  without names. If one of them is outside the European Union, say so with the
  safeguard in your privacy policy, which the notice links.
- **Web server logs.** A proxy or web server in front of the application writes
  addresses like `/o/a/…` and `/o/m/…` to its log. They open a person's answer.
  Switch off the access log for paths that start with `/o/` or mask them, and
  shorten IP addresses.
- **Backups.** The notice names the number of days of `BACKUP_KEEP_DAYS`
  (default 7). Set it to the real time, also when copies are kept elsewhere for
  longer ([configuration](configuration.md)).
- **After a restore** repeat the deletions before the application starts, see
  [backup.md](backup.md#open-date-polls-after-a-restore).
- **Objections and requests.** People write to the contact of the privacy
  settings. You delete their answer on the page of the poll.

## Counting clicks in newsletters

Nothing is measured unless a project chooses it (tab "Data" of the project
settings). With "Clicks per link", links in newsletters lead through your server
so that it can count how often each link is used
([ADR 0035](adr/0035-measuring-newsletters.md)). EventLetter stores nothing
about the reader. What your web server logs is your part:

- Switch off the access log for paths that start with `/t/c/`, or shorten the
  IP addresses in it.
- A proxy or content delivery network in front of the instance, such as
  Cloudflare, keeps logs of its own. Check what it stores and for how long, and
  name it in your privacy notice.

A sentence for your privacy notice; add the legal basis and the purpose for
your organisation:

- English: "Links in our emails lead through our server, so that we can count
  how often a link is clicked in total. In doing so we store nothing that makes
  you recognisable."
- Deutsch: „Links in unseren Mails laufen über unseren Server, damit wir zählen
  können, wie oft ein Link insgesamt geklickt wurde. Dabei speichern wir
  nichts, was Sie erkennbar macht.“
- Français : « Les liens de nos e-mails passent par notre serveur, afin que
  nous puissions compter combien de fois un lien est utilisé au total. Nous
  n’enregistrons rien qui permette de vous reconnaître. »

The sentence about storing nothing is only right if your logs are set up as
above.

## Comparing with a calendar

Invited people of a date poll can
[compare the dates with their own calendar](polls.md#comparing-with-ones-own-calendar).
This is off until you set `POLLS_CALENDAR_CHECK=true`, also after an update,
because you have to inform people about it first. A calendar can contain names,
health appointments or meetings of a party. EventLetter asks for an explicit
consent before every fetch, keeps only the times while the file arrives and
stores neither the address nor the calendar. The file as a whole still passes
through your server.

Before you switch it on:

- Enter the privacy details and the address of your privacy policy under
  **Settings**, **Privacy** of each project that shall offer it. Without them
  the box does not appear.
- Add the comparison to your privacy policy. Name there the providers that run
  the server and the connection for you, such as the hosting and a proxy or
  content delivery network, and the country and legal basis if one is outside
  the European Union. The notice on the answer page refers to your policy for
  these names. A proxy that ends the encrypted connection, such as Cloudflare,
  sees the address that people type in.
- Make sure that no proxy or server log records the content of requests.
- Add it to your record of processing activities, if you have to keep one.
- Leave it off if your polls are meant for children.
- A firewall for outgoing connections is a useful second line
  ([ADR 0038](adr/0038-fetching-calendars.md)).

A text for the record of processing activities; complete and check it:

> **Comparison with one's own calendar in date polls**
> Purpose: show invited people whether suggested dates are already taken.
> Legal basis: consent (Art. 6 (1) (a) and Art. 9 (2) (a) GDPR); for details of
> other people in a calendar legitimate interest (Art. 6 (1) (f)).
> Data subjects: invited people; people named in their calendars.
> Data: subscription address and content of the calendar file, of which only the
> times are evaluated; special categories are possible. A count of the attempts
> of each person.
> Recipients: the provider of the calendar (address of your server and time of
> the fetch); hosting and network service: (names).
> Third countries: (depending on these providers and on the calendar provider).
> Erasure: address and calendar with the end of the request, after about 15
> seconds at most; the count after 15 minutes.
> Protection: encrypted fetch, no log of address or content, filter to the
> times, limited number of fetches.

## AI assistants

With `MCP_ENABLED=true` a project can be connected to an
[AI assistant](ai-assistants.md). This is off by default. What the assistant
reads goes to the provider of the assistant.

- **Without personal data** it reads texts, numbers and names of groups. Texts
  you wrote yourself can still contain names.
- Every member can connect an assistant to a project with their own role. If
  nobody should, leave the interface off.
- **With names and answers** (`MCP_PERSONAL_DATA=true` and switched on in the
  project) you pass personal data to that provider. Before you switch it on:
  - Use a business account of your organisation with a data processing
    agreement (Article 28). A private account makes the provider a controller of
    its own. An account of a member's employer does not cover your organisation.
  - Check where the provider processes the data and on which basis
    (Article 44 and following). The built-in notice names the United States and
    standard contractual clauses; use it only if that is right for your provider.
  - Add the provider to your privacy notice and to your record of processing
    activities.
- **Special categories** (Article 9). Names cannot be switched on while the
  purpose of the organisation is unanswered in a project of the instance or a
  project names a special purpose. Do not switch it on for other projects that
  hold such data, for example about health.
- **API keys.** This protection covers the connection of assistants only. Any API
  key can read contacts through the REST API. Do not give a key to an assistant
  without the same checks; prefer signing in.
- If you run an instance for others, allow it only when your agreement with them
  covers passing data to a service of their choice.
- A model that runs on your own computer keeps the data with you.

## Questions of an event

Ask only what you need. Health information needs the question to be marked as
such, so that the person consents; do not ask about religion or political
opinion. Lists you download are outside EventLetter: protect them and delete
them yourself. Add the questions to your record of processing activities.

## Keys of the instance

If you switch on the [instance keys](admin-api.md) for monitoring or
operation: give each tool its own key with only the rights it needs, replace a
key before it expires, revoke keys that are no longer used and look at the
history now and then. The numbers per project carry the names of the projects;
handle them like other data about your users.

Before you restore a backup or start a copy of the instance, set
`SENDING_START_HELD=true`, so that nothing is sent by mistake. Do not write
personal data into the reason of a hold.

## What EventLetter does for you

- A project can open a public registration only when it names the controller,
  the supervisory authority and the purpose of the organisation. These
  protections have no switch.
- For a political, religious, ideological, trade union or other special
  purpose, the form asks for an explicit consent that is never pre-ticked and
  can be withdrawn.
- Registrations are deleted after a retention period, 3 months by default.
  This is a default of the product, not a legal period; a longer time needs a
  written reason.
- The names and answers of polls are deleted after the period of the project, 12
  months in new projects. **Projects from before version 0.7 have no period:**
  ask the people responsible to
  [set one](polls.md#how-long-answers-are-kept), and name it in the record of
  processing activities. Again, this is a default, not a legal period. A failed
  deletion is written to the log, tried again the next night and reported by the
  [state of the instance](admin-api.md) as `polls.deletion_overdue`.
- The change history of a poll keeps which member did what and when, and is
  deleted after 12 months.
- Open date polls cannot be opened for a political, religious, ideological or
  trade union purpose, or when somebody answers the question about sensitive
  information with "Yes" or "Not sure". Answers and addresses are deleted by a
  job that runs every hour, the public page sets no cookie, and the server log
  holds no link and no input of a person.
- Public pages carry no tracking and link to the source code of the running
  version (AGPL-3.0 section 13).

Details: [Events](events.md), [ADR 0032](adr/0032-privacy-by-default.md).

## Important notes before the start

The first administrator of an instance sees the page **Important notes before
the start** after signing in. It has to be read to the end and acknowledged
once ("I have taken note of these notes"); the instance then works as usual.
The notes repeat the list above in short form. They are information and add no
terms of use: they do not limit the rights under the AGPL. The acknowledgement
is stored with the version of the text, a hash of the text, the time and the
account. Administrators can read the notes again on the page **Licence and
notices**. A new version of the text is shown once more.

The demo instance does not show the page.

## Your own terms of use

If you want people to accept terms of use of your own when they create an
account, write them as a Markdown file and set `TERMS_FILE` to its path. With
the compose file in `deploy/`, put the file at `terms/terms.md` next to
`compose.yaml`; it is mounted read-only.

- The registration form then shows the text in a scroll area and asks for a
  tick before the account is created. The tick is checked on the server, and
  the version and hash of the text, the time and the account are stored.
- Without the file there is no such step.
- The text is yours. EventLetter provides the technique only and adds no
  terms. Do not copy terms of another organisation; ask a lawyer.
- A changed text is shown to people who register afterwards. Existing accounts
  are not asked again.
- Public registration for events needs no terms and no "accept": a person who
  registers for an event only gets the privacy notice.

The scroll area can be reached with the keyboard, a link "Jump to the end of
the text" skips the scrolling, and the tick is available at once if the text
fits on the screen or the browser does not run scripts.
