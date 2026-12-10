# 0009. Safe sending and participant follow-up

- Status: Accepted
- Date: 2026-12-10

## Context

Organisers are volunteers without technical background. Today they send an
invitation after a yes/no question that names neither the number of recipients
nor the group, they cannot see the email before it goes out, and they cannot
test it. The participant list is one long table without filter. Following up
works only through reminder rules prepared in advance; there is no way to
remind people who have not replied right now, or to write to the people who
accepted (changed room, minutes, thanks).

This record covers two steps for version 0.3.2. Both live in the events
modules and need no change to Keila files beyond what exists.

## Decision

### Step 1: send with confidence

- **Preview.** A page shows the invitation, update or reminder as it will be
  sent, built with the same code as the real email, for a sample participant
  and in the language of the event. Desktop and phone width.
- **Test email.** A button sends the email to the signed-in organiser only,
  through the event's sender, marked as a test in the subject. No participant
  state changes and no outbox entry is created for participants.
- **Send check.** The confirmation before sending shows the number of
  recipients, the segment or segments they came from, three sample names, the
  sender address and the language. It lists checks with a result each:
  sender set, start in the future, weekday written out next to the date,
  deadlines before the start, and a warning (not a block) when the text
  mentions an attachment ("attached", "Anhang", "pièce jointe" and similar)
  but no file is attached. Blocking checks stop the send; warnings can be
  confirmed.
- **Repeat warning.** If the same kind of mail was already sent for the event,
  the check says so with date and count. It does not block.

### Step 2: follow up with participants

- **Filter and search.** The counters above the participant list filter it
  (accepted, declined, no reply, maybe). A search field filters by name. Row
  actions move into a "More" menu.
- **Remind now.** A button sends the reminder email to participants who have
  not replied, after a check with the number of recipients. It uses the
  reminder layout and the existing dedupe so that nobody gets the same manual
  reminder twice within a day.
- **Message to a group.** Organisers write a subject and text, optionally with
  a PDF, and send it to accepted, to not replied, or to all invited
  participants who have not declined. The page shows the number of recipients,
  the preview and a test email as in step 1. The message is a new notification
  kind in the existing outbox, so rate limits, one email per person and
  unsubscribed contacts are handled as for invitations. Messages are listed in
  the change history with date, group and number of recipients.

### Not decided here

Guests, comments on replies, waiting list, choice questions and proxies are
separate decisions.

## Options not chosen

- **Undo window after sending:** emails leave through the sender's rate limit
  and cannot be recalled reliably; the check before sending is the safeguard.
- **Block repeated sends:** organisers sometimes need to resend after fixing a
  mistake; a clear warning is enough.
- **Open and click tracking to show who read the mail:** against the project
  principles.

## Consequences

- Sending takes one extra screen. In return, wrong groups, missing files and
  wrong dates are visible before anything leaves.
- Free messages are personal data processing like invitations: recipients are
  invited participants only, and nothing about individual reading is recorded.
- Preview and test email reuse the email builder, so every change of the
  invitation layout is previewed for free.
- New strings go to the `eventletter` Gettext domain with English source and
  German and French complete.
