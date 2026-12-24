# 0041. Interface for AI assistants (MCP)

- Status: Accepted
- Date: 2026-12-24

## Context

Organisers want to ask an AI assistant which events are coming up or how many
people have replied. Assistants connect to other software through the Model
Context Protocol (MCP). What an assistant reads goes to its provider, and texts
written by strangers can contain instructions that the assistant follows by
mistake.

## Options

1. **A separate service** in front of the REST API. One more container to
   install and update, and it would hold API keys.
2. **A library for MCP** inside the application. A new dependency for a
   protocol of which only four methods are needed.
3. **A small endpoint of our own** inside the application.

## Decision

Option 3: `POST /mcp`, JSON-RPC with one JSON answer per request.

- Off unless `MCP_ENABLED=true`, and always off in the demo.
- Protocol version 2026-07-28, which keeps no session. Clients of the versions
  2025-03-26 to 2025-11-25 that begin with `initialize` are answered too, also
  without a session. There is no event stream.
- Access with a project API key that may read (ADR 0034). Sign-in with OAuth
  is [ADR 0042](0042-sign-in-for-ai-assistants.md).
- The tools only read. Sending, changing, deleting and exporting do not exist
  as tools, so no setting and no text can switch them on.
- No lists of people. Results are built from a fixed list of fields. Contacts,
  participants, single replies, access codes, meeting links, signatures, the
  filter of a group and the text of campaigns are left out. Links and email
  addresses inside texts are replaced. Opens, clicks and unsubscribes appear
  from five recipients on.
- 60 requests per key and minute, at most 50 entries per answer. Repeated wrong
  keys from one address are answered with 429, valid keys are not affected.
  Messages may have 64 KB. Requests with the `Origin` of another
  website are refused.
- The log names the tool, the key and the project of a call, not its arguments
  or results.

## Consequences

- Titles and descriptions written by organisers can still contain names, or a
  code typed as text. The documentation says so.
- An API key that is given to an assistant can also be used with the REST API,
  which returns contacts.
- New versions of the protocol have to be added by hand.
