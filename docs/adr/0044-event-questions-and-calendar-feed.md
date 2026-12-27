# 0044. Questions of an event, calendar feed and shift calendar file

- Status: Accepted
- Date: 2026-12-24

## Context

Organisers need a few details with a reply (choice of meal, help with setting
up) and want the dates of a project in the calendar of their phone. Both were
collected with a second form or by hand until now. Helpers get no calendar
file for their shifts. The protected CalDAV and Nextcloud integration stays
postponed.

## Decision

### Questions

- An event has at most five questions, stored with the event. A question is a
  short text, a choice of one out of up to ten options, or yes/no. All of them
  are optional, so nobody is kept from replying.
- An event can also ask for the names of the guests.
- Questions and guest names are asked only once the project has complete
  privacy details (ADR 0032). The reply page then carries a short notice with
  a link to the full one, which guests can open without a personal link.
- They appear on the reply page and on the public registration page. Answers
  belong to the participant and are stored while the person attends or may
  attend. Declining, removing the participant, withdrawing the consent and
  deleting the contact erase them. Removing a question erases its answers.
- A registration that waits for confirmation holds the answers until it is
  confirmed or expires.
- Answers and guest names appear in the participant list and in its CSV and
  XLSX files, under the existing rights and export levels. They are not sent
  by email and not given to AI assistants or the REST API.
- **Retention:** the answers and guest names of an event are erased when the
  retention period of the project (ADR 0032) has passed after the event. This
  applies to everyone, also to invited contacts, whose name and reply stay.

### Health information

- A question about health (allergies, access needs) is marked as such by the
  organiser, with the purpose catering or access.
- Its answer needs an explicit consent for that question (Art. 9(2)(a) GDPR),
  never ticked in advance. Without the tick nothing is stored. The time, the
  wording version and the language of the consent are stored with the answer
  and deleted with it. This consent is separate from the one of the open
  registration (ADR 0032), which stays valid.
- Deleting the entry on the reply page withdraws the consent, also after the
  deadlines. The reply stays.
- Answers about health are erased **7 days** after the event.
- Free text fields that are not marked ask not to enter details about health,
  religion or political opinion.

### Calendar feed

- One read-only iCalendar feed per project, off by default. Members with the
  responsible role switch it on, replace the link or switch it off.
- The link holds an HMAC over the project and a counter. Raising the counter
  revokes all earlier links. Nothing secret is stored.
- The feed holds published and cancelled events that ended at most a year ago,
  with title, time, place, meeting point, description and external link. It
  holds no participants, replies, answers, access codes or links of online
  meetings, because the link can be passed on.
- The request is not logged, sets no cookie and is rate limited.

### Shift calendar file

The answer page of a helper list offers a calendar file with the shifts the
person signed up for.

## Consequences

- Upstream files are only touched for the routes.
- Calendar apps fetch a feed when they like, often only a few times a day.
- Free text can hold anything. The form for organisers asks to mark questions
  about health and not to ask about other special categories.
- The privacy notice changes; organisers who collect health information add it
  to their record of processing activities.
