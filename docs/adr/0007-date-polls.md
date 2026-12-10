# 0007. Date polls

- Status: Accepted
- Date: 2026-12-10

## Context

ADR 0003 plans polls in general (milestone 0.6.0). The first need is a date
poll, like Doodle: the organiser proposes several dates, invited people mark
each one, and the organiser then fixes the date and creates the event. This
record narrows the first step to that case and brings it forward. Choice
polls, votes and the newsletter block stay as in ADR 0003.

## Decision

### Model

- Context `Keila.Polls`, tables `polls`, `poll_options`, `poll_participants`,
  `poll_votes`, as in ADR 0003. A poll has a title, description, optional
  location, time zone, language, sender, template and signature (like events),
  a closing time and a state (`draft`, `open`, `closed`, `archived`).
- Options are date and time (or all-day) values, at most 20 per poll.
- An answer per option is `yes`, `maybe` or `no`. Missing means not answered.
  One row per participant and option in `poll_votes`.

### Invitation and answering

- Participants come from segments or contacts, snapshotted when the invitation
  is sent, with the same filters as events (unsubscribed or unreachable
  contacts are excluded by default).
- Each participant gets an HMAC-signed personal link with a link version,
  built with the code of events. The link shows the form (read-only `GET`);
  answers are saved with a `POST` and CSRF. Answers can be changed until the
  poll closes. Mail scanners cannot vote.
- Invitation and reminder mails go through the outbox, templates and
  rate limits of events. A reminder goes only to people who have not answered
  and can be switched off per poll.

### Results

- Organisers see a table: options as columns, people as rows, with totals for
  yes and maybe, and the best option highlighted. A CSV export needs the
  project admin role.
- Participants see after answering the totals per option, not the names of
  other voters. Organisers can choose "show names" for small groups.
- Option "anonymous": organisers see counts only. Who answered is stored,
  what they answered is not linked to the person.

### Fixing the date

- Closing a poll with a chosen option offers "create event": a draft event
  with title, description, location, language, template, signature and
  start time from the option, with the same invitees. Nothing is sent without
  a click. The poll links to the event and shows the chosen option.
- People who answered `no` for the chosen option stay in the event as invited
  participants; the organiser can remove them before sending.

### Delivery in steps

1. Data model, context, personal link and answer page.
2. Organiser screens: create, invite, results table, close, create event.
3. Reminders, emails in the languages of events, CSV export, documentation.

Each step ships with tests, Gettext strings (English source, German and French
complete) and a changelog entry. Release as 0.3.1 after step 3.

## Options not chosen

- **Reuse event participants for polls:** couples two lifecycles and makes
  later choice polls harder.
- **Public poll links without personal links:** anyone could vote repeatedly
  and names could not be tied to members.

## Consequences

- The link and outbox code of events is shared, not copied.
- The roadmap gets a row 0.3.1 for date polls. 0.6.0 keeps choice polls,
  votes and the newsletter block.
- Votes are personal data. The pruner removes polls of archived events after
  the same period as event data.
