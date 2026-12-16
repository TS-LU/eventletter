# 0034. API keys with rights and an end

- Status: Accepted
- Date: 2026-12-16

## Context

An API key did everything its owner may do in one project, including sending
campaigns, and never expired. A key that is copied into a script or lost stays
usable until somebody revokes it.

## Decision

- A key has rights: `read`, `write` and `send`. `send` covers sending and
  scheduling campaigns, sending single emails, submitting a form (which sends
  its emails), changing a campaign that is scheduled or being sent, or the segment or layout
  it uses,
  and changing a published event while people are on its waiting list, because
  whoever moves up gets an email. Rendering a message only needs `read`.
- A new key only reads unless more is chosen.
- A new key expires after 90 days.
- Keys that exist are not changed: they have no rights stored, may do
  everything and do not expire.

The rights are a list in the data of the token, so no migration is needed.

## Consequences

- Scripts with a new key need the rights they use, and a new key every 90
  days.
- A key with `write` can still change contacts, also those a scheduled
  campaign goes to.
- Old keys stay as powerful as before until their owner replaces them.
