# 0038. Fetching calendars from outside addresses

- Status: Accepted
- Date: 2026-12-22

## Context

People who are invited to a date poll shall be able to compare the dates with
their own calendar. For that the server has to fetch an address they type in.
Such an address can point at the network of the instance: the database, the
metadata service of a hosting provider, a router. A calendar also contains far
more than times: titles, places and names, some of them of other people.

The HTTP client in use (`req`) looks up the name itself when it connects. A
check before that proves nothing, because the second lookup can give another
answer.

## Options

1. Fetch in the browser. Calendar providers don't allow other sites to read
   their files (CORS), so it fails for the usual calendars.
2. `req` with a check of the address before the request. Open to a changed
   answer of the name server.
3. `mint`, the library below `req`, connected to the address that was checked.
4. A separate proxy for outgoing requests. Secure, but one more service for
   everyone who runs an instance.

## Decision

Option 3, in `Keila.SafeFetch`.

- Only `https`, port 443 and host names. One lookup, all addresses must be
  public, and the connection goes to these. The certificate is checked against
  the name. At most three redirects, each checked in the same way.
- 10 seconds, 5 MB, no compressed answers, four fetches at once, limited memory,
  in a process that ends with the request.
- There is no setting that allows private addresses. A calendar that can only be
  reached inside the own network doesn't work.
- The answer never says why an address was not reachable.
- The body is not collected. `Keila.Polls.CalendarTimes` drops everything but the
  times while the file arrives, and only the result leaves the process.
- Recurring entries are worked out with `ical` (MIT), pinned to one version,
  because the library is young and changes often. It only gets the rule and the
  start. Rules it gets wrong or that could run for long make a date "unknown"
  instead of giving a wrong answer.
- Neither the address nor the content is stored or logged.
- The answer page offers the comparison only when the operator has switched it
  on (`POLLS_CALENDAR_CHECK`), the project has complete privacy details and the
  person has ticked the consent. The address travels only in the body of the
  request and is taken out of it at once.
- `Keila.Polls.CalendarLimit` counts the attempts in memory and forgets each one
  when its time has passed. The rate limiter used elsewhere keeps counters for
  up to a day, longer than the privacy notice says.

## Consequences

Other features that fetch an address from a stranger use this module instead of
`req`. The list of special address ranges has to follow the IANA registries; it
is part of the maintenance day. An address of the instance itself that is public
can be contacted like any other server. A firewall for outgoing connections
remains a useful second line.
