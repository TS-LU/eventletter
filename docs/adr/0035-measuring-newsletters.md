# 0035. What a newsletter measures

- Status: Accepted
- Date: 2026-12-16

## Context

Keila measures opens with a pixel and clicks with links that are different for
every recipient, both switched on by default. That records what single people
read. A pixel and such links also reach into the device of the reader in the
sense of Article 5 (3) of the ePrivacy Directive (EDPB Guidelines 2/2023). An
organisation still wants to know whether a link in its newsletter is used.

## Options

1. Keep the measuring of Keila behind a switch that is off by default.
2. Count clicks per link without knowing who, and measure nothing else.
3. Measure per person for those contacts who have consented.

## Decision

Option 2 now; option 3 is left for later and needs consent first.

- Nothing is measured unless a project chooses "Clicks per link" on the tab
  "Data". A campaign can only be stricter than its project.
- A counting link is the same for every recipient. Stored are link, campaign,
  day and number. No pixel, no time of day, no address, no user agent.
- Counting starts at five recipients, so that a number does not point to a
  person.
- Links to the instance itself (unsubscribe, reply, consent) are never changed,
  and only links that are written like this in the campaign or its layout are
  counted, because other links may be made for one person.

Our reading is that counting in this way does not need consent under
Article 5 (3): the link is the same for everyone, it carries no identifier, and
nothing about a single person is read from the device or stored. This reading
is defensible but keeps a remaining risk. It is not a general permission, and
each operator has to judge it for their own case.

## Consequences

Numbers are clicks, not people, so there is no click rate and no list of who
clicked. Opens are not counted. A counting link goes through the server, so
logs of the web server or of a proxy in front of it can still hold addresses of
readers; [operator-duties.md](../operator-duties.md) says so.
