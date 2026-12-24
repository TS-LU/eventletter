# AI assistants (MCP)

An AI assistant can read events, email campaigns, groups and polls of a project
through the Model Context Protocol (MCP). You can then ask, for example, which
events are coming up and how many people have accepted.

The assistant **only reads**. It cannot send, change or delete anything.

## Switch it on

The person who runs the instance sets this in `.env` and restarts:

```sh
MCP_ENABLED=true
```

Without it the address `/mcp` answers 404. In the demo it is always off.

## Connect an assistant

1. In the settings of your assistant, add a connector (also called MCP server or
   app) with the address `https://news.example.org/mcp`.
2. The assistant opens EventLetter in the browser. Sign in, check the name of the
   assistant and where the access goes, choose **one** project and confirm with
   your password.

The assistant now reads this project with your role, and no more than the table
below. If your role changes or you leave the project, that applies at once.

This way needs HTTPS and an instance that the provider of the assistant can
reach from the internet. The instance itself also needs **outgoing** access by
HTTPS to the host in the `client_id` of the assistant, for example `claude.ai`,
because it reads the details of the program there. Without it the page says that
the details of the assistant could not be read, and only an API key works.

### End a connection

- **My account → Connected AI assistants** lists your own connections.
- **API Keys** in the project menu lists the connections of all members, for
  those who are responsible for the project.

A connection also ends after 30 days without use and when you change your
password.

### Which assistants may ask

Only assistants whose provider is listed in `MCP_CLIENT_HOSTS` can ask to be
connected, by default `claude.ai` and `chatgpt.com`. The host is the one in the
`client_id` of the assistant, the address at which the provider publishes the
details of its program. An assistant that has no such address cannot sign in; it
can use an API key.

With `*` any assistant may ask. Then somebody can send your members a link to a
connection page with a made-up name, so the members have to check the host.

### With an API key

For programs that cannot sign in:

1. Create a key under **API Keys** in the project menu. Leave it at the right to
   read. The key belongs to one project and expires after 90 days.
2. Enter these in the settings of your assistant:
   - Address: `https://news.example.org/mcp`
   - Type: Streamable HTTP
   - Header: `Authorization: Bearer <project API key>`

Keep the key out of the chat with the assistant. Delete it under **API Keys** to
end the access at once. Only responsible members can use keys.

## What the assistant sees

| Tool | Returns | Role |
|---|---|---|
| `list_events`, `get_event` | Title, description, place, time, state and the number of people per reply | Every role; the description from Helping on |
| `list_campaigns`, `get_campaign` | Subject, preview text, state, times, group, and the numbers of a sent campaign | Every role |
| `list_groups` | Name of each contact group and the number of active contacts | Editing and Responsible |
| `list_polls` | Title, state, and the number of people invited and answered | Every role |
| `list_participants`, `list_poll_answers` | Names with replies or chosen options, [only if switched on](#names-and-answers) | Helping, Editing and Responsible |

Unless names are switched on, it does not get participants or answers of single
people. It never gets email addresses and other details of contacts, access codes,
links to online meetings, signatures or the text of campaigns. Links and email
addresses inside titles, places and descriptions are replaced by `[link]` and
`[email]`. A code or a phone number typed into such a text is **not** recognised
and reaches the assistant.

Opens, clicks and unsubscribes are left out for campaigns with fewer than five
recipients. Opens and clicks are also left out when none were measured.
`link_clicks` counts clicks, not people.

## Names and answers

A project can share the names of people with their replies to events and the
options they chose in polls. This is off by default. It needs all of this:

1. The operator sets `MCP_PERSONAL_DATA=true` in `.env` and restarts.
2. **Every** project of the instance has answered the question about the purpose
   of the organisation (project settings, **Privacy**), and none names a special
   purpose. Otherwise it is locked for the whole instance.
3. A responsible member opens **Privacy** in the project settings, names the
   provider and confirms that the organisation has a business account with a data
   processing agreement, that its privacy notice names the provider, and that the
   project holds no special categories of data.
4. Assistants that were connected before have to be connected again.

The conditions are checked at every request. Never shared are email addresses,
phone numbers and other fields of contacts, remarks, numbers of guests, attendance
and personal links, nor answers to anonymous polls and to polls with a public link.
People who ever gave an explicit consent to special categories of data for an event
of the project are left out of both lists, also after they withdrew it.

**Privacy** in the project settings lists the latest retrievals with time, member,
tool and number of people. They are kept for a year.

While it is on, the privacy notice of the registration of events names the
provider. People you invite in another way have to be informed by you.

## Data protection

- What the assistant reads goes to its provider. Titles, descriptions and group
  names that you wrote can contain names.
- **An API key can do more than the tools above.** Whoever has it can read the
  contacts of the project through the [REST API](api.md). Give it only to a
  program you trust with them.
- An assistant that runs on your own computer keeps the data with you.

See also [what an operator should check](operator-duties.md#ai-assistants).

## Limits

A connection or key may make 60 requests a minute (`MCP_RATE_LIMIT_PER_MINUTE`, `0` for no
limit). After 20 wrong keys from one address within ten minutes, further wrong
keys are answered with 429, and so are further wrong codes and refresh tokens
after 100. Valid ones keep working. A message may have 64 KB.
Use HTTPS, because the key is part of every request.

Protocol versions: 2026-07-28, 2025-11-25, 2025-06-18 and 2025-03-26. Details:
[ADR 0041](adr/0041-interface-for-ai-assistants.md),
[ADR 0042](adr/0042-sign-in-for-ai-assistants.md) and
[ADR 0043](adr/0043-names-for-ai-assistants.md).
