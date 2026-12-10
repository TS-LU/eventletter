# 0005. PDF attachments for campaigns

- Status: Accepted
- Date: 2026-12-10

## Context

ADR 0003 added PDF attachments for event emails. Clubs also want to attach a
PDF to a normal campaign, for example an invitation card that would otherwise
be sent as an image with a link. `DeliveryWorker` already adds every row of
`message_attachments` to the email it builds, so only the owner of the files
and the creation of the rows for campaign messages are missing.

## Decision

- **One private file store.** The table `events_attachments` also holds
  campaign files: `event_id` becomes optional, a new `campaign_id` is added,
  and a check constraint requires exactly one of the two. Content stays in the
  database, is never served under a public URL and is part of every backup.
- **Rules as for events:** PDF only (magic bytes checked), at most 5 files and
  10 MB per campaign together, files belong to the campaign's project. The
  limit is checked on upload and again when sending starts.
- **Sending:** when `deliver_campaign` creates the messages, it creates one
  `message_attachments` row per message and file. Test emails carry the files
  too. Files can be added or removed while the campaign is a draft; once
  sending has started they are fixed.
- **Campaign editor:** a section "Attachments" with upload, file name, size,
  total size, a download link for organisers and a remove button. A note
  shows that a mail grows by about a third (base64) and that providers often
  refuse mails above 10 to 25 MB.
- **Copy and delete:** copying a campaign copies its files; deleting a
  campaign deletes them. The message pruner removes attachment rows with the
  message bodies, as decided in ADR 0003.
- **Not in scope:** images and other file types, inline images, download links
  for larger files. They can follow in a later decision.

## Consequences

- The Neijoerschpatt invitation can go out as a campaign with the PDF.
- Database and backups grow with every attached file. The backup guide
  already names attachments.
- Deleting a file that unsent messages refer to is blocked by the rule that
  files are fixed once sending has started.
- Delivery fails, instead of sending an incomplete mail, if a file is missing
  (existing behaviour from ADR 0003).

## Amendment of 2026-12-10: files on the public archive page

The public archive page of a campaign (`/archive/:id`) did not show the
attached files, so readers of the web version could not see that the email
carried a PDF.

- The archive page always lists the campaign's files with name and size.
- New campaign setting "Make attachments downloadable in the archive",
  default off. Only when it is on, each entry is a download link. Many files
  (agendas, forms) are meant for the recipients only, so nothing becomes
  public by default.
- Download route `GET /archive/:id/attachments/:attachment_id/:token`. The
  token is an HMAC of the attachment id with `SECRET_KEY_BASE`, compared in
  constant time, so links cannot be guessed. The route answers 404 when the
  setting is off, the campaign is not shared, or the token does not match.
  Switching the setting off stops all links at once.
- The files stay private in the database. The response sets
  `application/pdf`, `X-Content-Type-Options: nosniff`, a safe
  `Content-Disposition` and `Cache-Control: private, no-store`.
- The campaign editor shows a note next to the setting that anyone with the
  archive link can download the files.
- Planned for 0.3.0 as one pull request with tests, Gettext (English source,
  German and French) and a changelog entry.
