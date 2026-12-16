# 0032. Privacy by default for the open registration

- Status: Accepted
- Date: 2026-12-13

## Context

The open registration (ADR 0031) collects names and addresses of people who
are not yet contacts. Whoever runs an instance is the controller of these data.
The software cannot take that responsibility, but it can make the safe way the
default and refuse to open a public form when nobody is named.

The software is used by clubs, companies and teams in many countries. It
therefore holds no rule of one organisation or one country; the operator
enters who is responsible and which authority supervises.

## Decision

- **No switch.** The protections below cannot be turned off.
- **Readiness.** A project can open the registration of an event only when it
  names the controller (name, address, email for privacy requests), the
  supervisory authority, the data protection officer if one is appointed, and
  has answered the question about the purpose of the organisation. Public
  pages close when one of these is removed later.
- **Purpose of the organisation.** Asked when a project is created, with no
  preselection: none, political, religious, ideological, trade union, other
  special categories (several may apply). It can be changed in the settings;
  every change is logged with time and account.
- **Explicit consent.** If a purpose is set, the form carries a box that is
  never pre-ticked. The consent is stored with the registration together with
  time, wording version and language, moves to the participant when the
  registration is confirmed, and is deleted with it.
- **Withdrawal.** The reply page and every email of the event carry a way to
  withdraw. A link in an email shows a page first; only the button changes
  anything, so mail scanners withdraw nobody. The person is signed out, also
  after the deadlines, and name and address are deleted when the person is in
  the project only because of registrations and in no other active event.
  The copy that the trash would keep is not made.
- **Retention.** Registrations are kept for a number of months after the last
  event of a person, 3 by default (a default of the product, not a legal
  period). A longer time needs a written reason. A daily job deletes the
  contact and the emails to its address in the send log. Participants stay as
  anonymous rows, so counts remain. The notice names the days after which
  deleted data are gone from the backups (`BACKUP_KEEP_DAYS`).
- **Who is written to.** Contacts that exist only because of a registration are
  left out of every campaign. The contact group of an event is the one
  exception, until the event has ended. They are not offered for invitations to
  other events or polls.
- **No tracking.** Registration pages and emails load no external content, and
  the emails carry no open or click tracking. What newsletters measure is in
  [ADR 0035](0035-measuring-newsletters.md).
- **Notice.** Two stages: a short text next to the form and a page with the
  details (controller, purposes and bases, data, time until confirmation,
  recipients, retention, rights, complaint to the authority).
- **Source link.** Public pages link to the tag of the running version in the
  public repository, or to `SOURCE_CODE_URL` for a modified version.

The texts are not legal advice; each operator has them checked for their
organisation. Raising `Keila.Privacy.consent_version/0` marks a changed
wording.

## Consequences

- Existing projects have to fill in the privacy settings before they can open
  a registration. Registrations that are open now close until they do.
- A registration needs a click on a box for projects with a special purpose.
- Operators remain responsible: records of processing, contracts with
  processors, an assessment where needed, and their own privacy policy. The
  documentation lists these duties.
