# 0029. Votes, choices and helper lists

- Status: Accepted
- Date: 2026-12-13

## Context

Date polls (ADR 0007, ADR 0011) answer one question: when. Clubs, companies and
teams also ask what (a text to choose), whether (yes or no) and who helps (tasks
or shifts with a number of places). Common poll tools cover these cases, and
people should not need a second tool for them.

## Options

1. **A new module per question.** Clean, but invitations, personal links,
   reminders, outbox and results would exist twice.
2. **One poll with a kind.** The kind decides which fields an option has, how
   people answer and how the results are shown. Everything else is shared.

## Decision

Option 2.

- `polls.kind` is `date`, `vote`, `choice` or `helpers`. Existing polls are
  date polls. The kind is set when the poll is created and does not change.
- A vote has the fixed options yes, no and abstain, and each person chooses one.
- A choice has texts as options, and `max_choices` says how many a person may
  choose (empty means no limit).
- A helper list has tasks or shifts with a time and a number of places.
- `poll_options` gets `label` and `capacity`; `starts_at` is optional.
- Answers stay in `poll_votes`: a chosen option is `yes`, the others are `no`.
- Places are counted and checked in the same transaction that stores the
  answers, with the poll row locked, so that two people cannot take the last
  place.
- `results_hidden` keeps counts and names from participants until the poll is
  closed. The number of free places stays visible, because people need it to
  choose.
- Creating an event from a poll stays a function of date polls.
- A vote is an opinion poll. It is only binding where the statutes of the
  organisation allow online votes, and the interface says so.

## Consequences

- One migration that adds columns and makes `starts_at` optional. No data
  changes.
- Pictures as options and a calendar view for date polls are not part of this
  decision.
