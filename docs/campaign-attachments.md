# PDF attachments for campaigns

Newsletters (campaigns) can carry PDF files, for example an agenda or a
registration form. The files go out as real email attachments, not as links.
The design is described in [ADR 0005](adr/0005-campaign-attachments.md).

## Adding files

1. Open the campaign in the editor.
2. Below the editor, the section **Attachments** lists the files of the
   campaign with name and size, and the total size.
3. Choose a PDF file. It is uploaded and added right away.
4. A file can be removed with **Remove** and downloaded with a click on its
   name. Downloads in the editor are only available to signed-in users of the
   project.

Test emails sent from the editor carry the same files.

## Limits

- Only PDF files. The file content is checked, not only the file name.
- At most 5 files and 10 MB in total per campaign. The limits are checked on
  upload and again when sending starts. If they are exceeded at that point,
  the campaign is not sent.
- Email encoding makes attachments about a third larger. Many email providers
  refuse messages above 10 to 25 MB, so keep files small.

## Sending, copies and deletion

- Files can be changed until sending starts. After that they are fixed.
- Each message records the files it was created with (table
  `message_attachments`), like event emails.
- Copying a campaign copies its files. Deleting a campaign deletes them.
- The API can copy a campaign too:
  `POST /api/v1/campaigns/:id/actions/clone` with the project API key. The
  optional body `{"data": {"subject": "...", "segment_id": "...",
  "sender_id": "..."}}` changes these fields of the copy, for example to send
  the same campaign again to one contact. The copy is a draft with the same
  files; it is sent with `actions/send` or `actions/schedule` as usual.
- The files are stored in the database. Old message records are removed
  together with the messages.

## Files on the public archive page

When the public link of a campaign is enabled, its archive page
(`/archive/<key>`, see [public addresses](public-addresses.md)) lists the files with name and size below the email, so
readers of the web version see that the email carried files.

- By default the files cannot be downloaded there; the page says that they
  are only available to the recipients.
- The campaign setting **Make attachments downloadable in the archive**
  (off by default) turns each entry into a download link. Anyone who has the
  archive link can then download the files.
- Download links carry a token (an HMAC of the file id with
  `SECRET_KEY_BASE`), so they cannot be guessed. They answer "not found"
  when the setting is off, the public link is disabled or the token is
  wrong. Switching the setting off stops all links at once.
- Files are sent with `Cache-Control: private, no-store` and
  `X-Content-Type-Options: nosniff`.

See the [amendment to ADR 0005](adr/0005-campaign-attachments.md).
