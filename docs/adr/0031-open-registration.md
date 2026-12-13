# 0031. Open registration with confirmation by email

- Status: Accepted
- Date: 2026-12-13

## Context

Invitations reach the people who already are contacts. An open day or a course
is also for others. They need a public page to register, without that page
becoming a way to fill the contacts with invented addresses or to send emails
to strangers.

## Decision

- An event can allow anyone to register (`visibility` public, not for events
  that only inform). Its page is `/e/register/<event>`. It takes
  registrations while the event is published, before the reply deadline and
  the start.
- The form stores only a pending registration and sends one email with a link.
  A contact and a participant exist only after a click on the confirmation
  page (`POST`), so that mail scanners register nobody.
- The token is random, stored as a hash and valid for 48 hours. A pending
  registration is deleted when confirmed or expired.
- The confirmation email holds nothing the visitor typed, so the form cannot
  carry a stranger's message.
- Limits for confirmation emails: one per address, event and hour; three per
  address and hour and five per day; 100 per event, 300 per project and 1000
  per instance and hour. Sent emails are counted in their own table with a
  keyed hash of the address, so confirming or deleting a registration frees
  nothing. A reached limit is logged.
- The form accepts 30 submissions per visitor and hour where the address of
  the visitor is known, besides the limit of all public pages. A hidden field
  stops simple programs.
- A contact that registration creates is marked and left out of emails to all
  contacts. It gave its address for one event, not for a newsletter. It is in
  a contact group of the event.
- A project can name who is responsible for the data and link a privacy
  policy; the form shows both.
- An hourly job removes expired registrations and counted emails older than a
  day.
- The page answers the same whether an address is known or not.
- A known contact keeps its data and status. The stranger who typed its
  address cannot change anything, only the owner of the mailbox can confirm.
- Places and the waiting list apply at the time of confirmation (ADR 0030).
  The person then gets the confirmation with the personal link.
- A draft can open its registration without sending invitations. Who
  registered that way does not get an invitation later.

## Consequences

- Two migrations with two new tables and two project settings.
- The instance sends emails on request of visitors. Organisers choose it per
  event.
