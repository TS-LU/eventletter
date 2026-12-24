# 0042. Sign-in for AI assistants (OAuth)

- Status: Accepted
- Date: 2026-12-24

## Context

With [ADR 0041](0041-interface-for-ai-assistants.md) an assistant needs a project
API key. The assistants that people use in the browser do not accept one: they
send the person to the application to sign in (OAuth 2.1, as the Model Context
Protocol prescribes). A key also opens the REST API with all contacts, and only
responsible members have one.

## Options

1. **An external service** for sign-in. Another service to run, for one feature.
2. **A library.** Boruta (2.3.9) is maintained, but its changelog names neither
   clients that identify themselves with an address nor tokens bound to one
   resource. Both are needed here and would have to be added around it.
3. **The few endpoints that are needed**, on top of the tokens, sessions and
   roles that exist.

## Decision

Option 3.

- **One flow:** authorization code with PKCE (S256) for public clients, and
  refresh tokens. No client secrets, no other grants.
- **Clients** are named by an `https` address with their details (Client ID
  Metadata Document). Dynamic registration is not offered: it is deprecated in
  the protocol and would let anybody fill a table. The document is fetched like
  a calendar of [ADR 0038](0038-fetching-calendars.md), without redirects, and
  only after the person has signed in.
- **Only listed hosts** (`MCP_CLIENT_HOSTS`) may ask. Otherwise anybody could
  publish a client with a familiar name and send members a link to it.
- **Return addresses** have to match the document exactly. Only the port of a
  program on the person's own computer may differ (RFC 8252). The page then
  warns that any local program can use the name.
- **The page to agree** names the client, its host and where the access goes. It
  asks for one project and for the password again, like a new API key
  ([ADR 0034](0034-api-keys-with-rights.md)). It cannot be shown in a frame. What
  was checked is signed into the form, so the answer fits what was shown.
- **Rights** are those of the person, looked up at every request: each tool needs
  the permission of the page with the same content
  ([ADR 0028](0028-project-roles.md)). There is one scope, `read`.
- **Tokens** are random and stored as hashes. They only work at `/mcp`, not for
  the REST API. A code is valid for two minutes, an access token for an hour, a
  refresh token for 30 days and once.
- **Reuse** of a code, or of a refresh token later than 30 seconds after its
  first use, ends the connection. Within the 30 seconds the second request is
  only refused, because clients sometimes refresh twice at once.
- A connection ends with a new password, when a member ends it, or after 30 days
  without use.

## Consequences

- An assistant that supports neither such an address nor an API key cannot
  connect.
- An instance without outgoing access to the host of the client cannot check it,
  so nobody can connect an assistant there by signing in.
- Assistants of other providers need an entry in `MCP_CLIENT_HOSTS`.
- A client whose answer to a refresh got lost has to be connected again.
- Changes of the OAuth and MCP specifications have to be followed by hand.
