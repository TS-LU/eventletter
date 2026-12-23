# 0003. Attachments, access codes and polls

- Status: Accepted, amended on 2026-12-10
- Date: 2026-12-10

## Context

The first organisation using EventLetter invites its delegates' council by
email. Each invitation carries the signed agenda as a PDF attachment and an
access code for the meeting room. Organisers also want to ask members for
their opinion: a date poll (find a date among several proposals) and simple
votes, answered from an email or a newsletter.

ADR 0002 offers the calendar file only as a download, because Keila's
messages have no attachments: `Keila.Mailings.DeliveryWorker` builds the
`Swoosh.Email` from the stored `messages` row (subject, text and HTML body,
headers) and nothing else. Uploaded files are handled by `Keila.Files`.

## Decision

### Attachments

- New table `message_attachments` (message id, file id, filename, content
  type, position). Existing Keila tables are not changed.
- `DeliveryWorker` adds every attachment of a message with
  `Swoosh.Email.attachment/2`, reading the file through `Keila.Files`. A
  missing file fails the delivery with a clear error instead of sending an
  incomplete message.
- Events get an attachment list (file ids). Invitations, updates and
  reminders carry the event's current attachments.
- Allowed: PDF only at first; at most 5 files and 10 MB in total per event.
  The limit is configurable. Files are stored like other uploads and removed
  with the event's archive pruning.
- The reply page lists the same files for download (participants only).
- The message pruner removes attachment rows together with message bodies.
- Campaign attachments are not part of this decision; they can reuse the table
  later.

### Access codes

- Events get an optional `access_code` (short text) and a flag whether it is
  shown in emails.
- The code is available as `{{ event.access_code }}` in event email templates
  and is shown on the reply page to invited participants only.
- It is never included in exports, the audit log, the public event page or
  ICS files. Changing it does not send an update by itself.
- The code is set by the organiser and is valid only for that event's day
  (it is issued by the venue). The reply page stops showing it once the event
  has ended.
- One code per event. Per-participant codes are not planned; attendance is
  covered by the attendance list (0.3.0).

### Polls

- New context `Keila.Polls` with tables `polls`, `poll_options`,
  `poll_participants` and `poll_votes`, following the patterns of ADR 0002:
  participant snapshot from segments or contacts, HMAC-signed personal links
  with a link version, read-only `GET`, votes by `POST` with CSRF, outbox and
  audit entries, no public list of voters.
- Kinds: `date` (each option is a date and time; answers yes, maybe, no;
  the organiser can turn the winning option into an event) and `choice`
  (single or multiple choice, optional abstention).
- Settings: closing time, results visible to participants after voting or
  only after closing, anonymous results (organisers see counts only).
  Anonymous polls store who voted, but not what.
- Newsletter integration: a poll block in campaigns renders one link per
  option for date and single-choice polls; the link leads to the reply page,
  where the vote is confirmed with a `POST`. Mail scanners cannot vote.
- Polls are not a replacement for formal elections with secret ballot.

### Milestones

- 0.2.0 additionally covers attachments and access codes.
- New milestone 0.6.0: polls, including the newsletter block.

## Options not chosen

- **Download link instead of attachment:** simpler and keeps mails small, but
  the organisation expects the agenda in the email itself, and members are used
  to it. The download is offered in addition.
- **Storing attachments inside `messages`:** would change a Keila table and
  duplicate the file per recipient.
- **An external poll service:** would send member data to a third party and
  load third-party scripts.

## Consequences

- Each invitation with attachments is larger; sending limits of the SMTP
  provider must allow the total size times the number of recipients.
- Attachments increase the chance of spam filtering; the documentation
  recommends PDF only and small files.
- Polls reuse the link and outbox code from the events module, so that code is
  written to be shared from the start.

## Amendment of 2026-12-10: where attachment files are stored

The decision above says attachments are read "through `Keila.Files`". That
is changed. `Keila.Files` stores uploads for the editor and serves every file
publicly under `/uploads` (`Plug.Static`). An agenda stored there could be
fetched by anyone who knows or guesses the file name, without a reply link.

- Attachment files are stored privately in the database, as binary data in a
  table of their own (content type, filename, size, checksum). Nothing is
  written to the uploads directory and no public URL exists.
- The table `message_attachments` stays as decided. It refers to the stored
  file instead of a `Keila.Files` id.
- Files are only served on the reply page, to invited participants with a
  valid session, and are attached to emails by the delivery worker.
- The size limits are unchanged: at most 5 files and 10 MB in total per event.
- The backup guide gets a note that attachments are part of the database dump.
- The access code is stored as a plain event field with a flag whether it is
  shown in emails. It is available to templates as `event.access_code`, shown
  only to invited participants and hidden once the event has ended.

## Amendment of 2026-12-22: the poll block in newsletters

The decision under "Polls" says that the block renders one link per option and
that the link leads to the reply page. It is changed. The reply page is reached
only through a personal link, so such a block would have to put a different
link into every copy of the newsletter.

- A newsletter never contains a personal answer link. It reaches people who are
  not invited, it can be forwarded, and whoever has the link answers as its
  person. In an anonymous poll the link must not even be stored with the email.
- The block is finished text, written once when it is inserted, like the block
  of an event. Sending and rendering are not changed (ADR 0018).
- It has no button and says that invited people answer through the link in
  their invitation email. A poll that everybody may open gets a button to its
  public page; `Keila.Polls.CampaignBlocks.target/1` is the one place that
  decides this.
