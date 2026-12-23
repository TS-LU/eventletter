# 0037. Open date polls without a contact

- Status: Accepted
- Date: 2026-12-22

## Context

A date poll (ADR 0007) can only be answered by contacts who were invited with a
personal link. Groups that look for a date with people outside their contact
list need one link that anyone can open.

The answers then come from people who are not contacts and did not ask to
become one. The rules of the open registration (ADR 0032) apply in spirit, but
a poll needs less: no account, no confirmed address, no contact.

Rows of `poll_participants` always belong to a contact. An empty `contact_id`
means that the contact was deleted: the link stops working and the votes are no
longer counted. Open answers can therefore not be stored there.

## Decision

### Scope

- **Date polls only.** Votes, choices and helper lists stay with invited people.
- **Either open or invited.** A poll is made open while it is a draft and then
  takes no invited participants. This keeps the two kinds of answers apart in
  every count, list and export.
- **Never anonymous.** Organisers see each answer. An open poll cannot be
  anonymous, and no text calls it that. Names of others, remarks and places per
  date are not available either.
- **No conversion.** An event created from the poll takes over the date only.
  Nobody becomes a contact or a participant of the event. An address that also
  belongs to a contact is neither linked nor updated.

### Who can use it

An open poll can be opened, and its page answers, only while all of this holds:

- the project passes `Keila.Privacy.missing/1` and has a link to its privacy
  policy;
- the project has no purpose that makes a participation a special category of
  data;
- the organiser has answered "no" to the question whether taking part or an
  answer can reveal health, origin, political opinion, religion or belief,
  trade union membership, sex life or sexual orientation. "Yes" and "not sure"
  both lock the poll and point to personal links. The answer is stored with
  time and account, and is asked again when title, description, place, meeting
  link or dates change;
- the instance is not a demo;
- no answer in the instance is more than 24 hours past its deletion date.

The conditions are checked on every request, not only when the poll is opened.
If one fails later, the public page closes. People can still see and delete
their own answer.

### Data

Five new tables; `polls` is not changed.

| Table | Content |
|---|---|
| `poll_open_settings` | one row per open poll: key of the public link, show counts, days until deletion and reason, answer to the question above, maximum of answers, time of the first answer, number of reported entries, final count |
| `poll_open_responses` | name or initials, optional address, what the address is for, time of confirmation, random link key |
| `poll_open_votes` | one answer per response and date |
| `poll_open_notifications` | which email belongs to which response |
| `poll_open_sends` | keyed hash of an address and the time, for the sending limit |

A separate settings table avoids new columns on `polls`, which would break the
restoring of older trash entries. The draft and its settings go to the trash
together. Answers never do.

### End and deletion

- The end (`closes_at`) is required. Default and latest value is the last
  proposed date. From the first answer on it can only be moved to an earlier time.
- The poll has ended at `closes_at` or when it is closed, whichever comes first.
  Nothing depends on somebody pressing "close". After the end neither answers
  nor dates change.
- Answers are deleted 30 days after the end. 0 to 90 days can be set; more than
  30 need a written reason. From the first answer on the time can only be
  shortened, also when that answer was deleted since.
- What remains is the chosen date, and the number of answers if there were at
  least five.
- A person can delete their answer as long as it is stored, also after the end.
  Organisers can delete single answers or all of them.
- An hourly job deletes. Everything that reads answers also filters by the
  deletion date, so a late job shows nothing. Overdue rows are logged as an
  error, shown in the operations status and close open polls (see above).
- Deleting an answer deletes its votes, its emails including the row in the send
  log, and its notifications in one transaction. One log line names the internal
  id, without name or link, so that an operator can repeat single deletions
  after restoring a backup.

### Personal link

- Each answer has a random key of 128 bits. The link holds the key and an HMAC
  made with `SECRET_KEY_BASE` (`Keila.PersonalLinks`, own purpose). The database
  alone therefore opens no answer, and an email that is sent again can still
  carry the link. A key that is stored only as a hash could not be sent again.
- The stored email holds a placeholder; the link is filled in on delivery, as
  for anonymous polls.
- The page after sending always shows the link with a button to copy it, so
  people without an address can change or delete their answer.
- Opening the link changes nothing. It is exchanged for a short session and
  redirects to an address without the key.
- The session is an own encrypted cookie: path `/o`, two hours, `HttpOnly`,
  `SameSite=Lax`, `Secure` with HTTPS. Pages under `/o` do not use the general
  session, whose cookie stays for 30 days. Forms carry a signed token instead of
  the session based one.

### Email

- The address is optional. Two boxes, not ticked, say what it is for: send me my
  link, tell me the date.
- The first email goes out for either box. It names the poll and the
  organisation and holds the link, but nothing the visitor typed. The page
  behind it offers "This is my answer" and "This was not me". The first confirms
  the address, the second deletes the answer and counts a reported entry that
  organisers see.
- Without a confirmation the address and its email are deleted after 48 hours.
  The answer stays.
- The date goes only to confirmed addresses that asked for it, when the date is
  chosen. The address is then deleted. It is deleted 14 days after the end at the
  latest, and never later than the answer. A date chosen or changed after that
  is not sent; the email says so.
- An address that was only for the link is deleted once it is confirmed or
  reported and the email has been sent, after 48 hours at the latest.
- At most three emails go to one address in 24 hours in the whole instance. The
  first email is dropped beyond that; the email with the date waits.
- These emails load nothing from outside, use no template, and are not linked to
  a contact with the same address.

### Counts for participants

- Off by default. From the first answer on they can only be switched off,
  because people were told whether others see counts. If switched on, people with
  the public link see the counts
  after the end, and only for dates that at least five people have answered.
  Counts that move while a poll runs would tell what the latest person answered.
- Once an answer is deleted after the end, the counts are no longer shown,
  because the difference would tell that answer.
- The page says that equal answers of everybody tell what each person chose. No
  minimum prevents that.
- Five here and three for anonymous polls (ADR 0029) differ on purpose: these
  counts go to anyone who has the link, not only to invited people.

### Privacy notice

- The page shows a short notice above the send button and the full one on its
  own page, in the language of the poll (`KeilaWeb.OpenPollNotice`). The texts
  name the controller from the privacy settings and the times of this poll. The
  right to object is set apart.
- The notice gives every time with "about": the job that deletes runs once an
  hour, so a deletion can be up to an hour late.
- Without texts the page takes no answers. A change of the texts needs a legal
  review.

### Misuse

- A field that people do not see; if it is filled, nothing is stored.
- Separate limits for page views, answers and emails, per poll and per visitor.
  They do not share a bucket with personal links, so a flood on one poll does
  not block replies to events.
- The visitor is counted by an HMAC of the IP address. Its key is random, lives
  in memory only and changes every day. No counter is older than 24 hours and
  none is linked to an answer.
- Without a known address (`TRUSTED_PROXIES`) only the limits per poll and
  instance work. The poll page tells the organiser.
- At most 100 answers per poll; the organiser can raise it to 1,000.
- No captcha, no tracking, no external content.

### Exports

Answers are in no export by default: not in the project export, the archive PDF,
a dossier or the API. Organisers can download the list of one poll if the
project allows lists of people (ADR 0025). The page names the purpose and the
date by which the file has to be deleted.

## Consequences

- Organisations with a political, religious, ideological or trade union purpose
  cannot use open polls. They invite contacts with personal links.
- Someone who mistypes their address gives a stranger access to their answer.
  The field asks to check the address, and the stranger can delete the entry.
- A new `SECRET_KEY_BASE` invalidates all personal links, as for events.
- Backups keep deleted answers until they expire (`BACKUP_KEEP_DAYS`). The
  notice names the days; the operator has to set the real value. After a restore
  the release tasks `purge_open_polls` and `delete_open_answers` repeat the
  deletions (`docs/backup.md`).
- The operator remains responsible for the balancing of interests, the record of
  processing and polls aimed at children. `docs/operator-duties.md` says so.

## Not chosen

- **Empty contact in `poll_participants`:** means "contact deleted" everywhere.
- **Running counts from five answers on:** a comparison before and after an
  answer tells that answer.
- **Link key stored only as a hash:** the link could not be sent again, or would
  be readable in the stored email.
- **Consent for special categories:** needs proof, withdrawal and its own review.
  A later decision.
