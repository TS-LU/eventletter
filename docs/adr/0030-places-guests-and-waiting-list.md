# 0030. Places, guests and a waiting list

- Status: Accepted
- Date: 2026-12-13

## Context

An excursion or a course has a limited number of places. Events could already
limit them, but a reply to a full event was simply refused, and someone who
brings a partner could not say so.

## Decision

- An event says how many guests each person may bring (`max_guests`, 0 by
  default). Guests take places like the person who brings them.
- With `waitlist_enabled`, a reply that finds no place puts the person on the
  waiting list. It is off by default, so existing events behave as before.
- Places that become free (a decline, fewer guests, a removed participant, a
  higher capacity) go to the waiting list in the order in which people joined
  it, at once, until the event starts. Who does not fit with their guests
  waits on, and a smaller group behind them can move up.
- Moving up sends an email. The person can decline as usual.
- Whoever has a place keeps it. Asking for more guests than there is room for
  is refused and changes nothing.
- Every change happens with the event row locked, so that two replies cannot
  take the last place.

## Consequences

- One migration that only adds columns.
- The number of expected participants includes guests.
- The guests have no names. A list with names would need more data about
  people who are not contacts.
