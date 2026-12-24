# 0043. Names and answers for AI assistants

- Status: Accepted
- Date: 2026-12-24

## Context

The tools of [ADR 0041](0041-interface-for-ai-assistants.md) return numbers. "Who
has not replied yet?" needs names. These then go to the provider of the assistant,
usually also to the United States. With a business account the provider is a
processor of the organisation, with a private account it is a controller of its
own, and the application cannot tell the two apart. For a party, a church or a
trade union, a name on a list already tells something that Article 9 of the
General Data Protection Regulation protects.

## Options

1. **No names at all.**
2. **Names as far as the role allows**, as on the pages.
3. **Off, with a switch** for the operator and one for each project, and a lock
   for organisations with a special purpose.

## Decision

Option 3. An assistant gets names only if all of this holds, checked at every
request and in the same way for a connection and an API key:

- The operator has set `MCP_PERSONAL_DATA=true`.
- **No project of the instance** names a special purpose
  ([ADR 0032](0032-privacy-by-default.md)), and every project has answered that
  question. The purpose describes the organisation: a neutral project next to it
  would still tell who is close to it. An open answer counts as a special purpose.
- A responsible member has switched it on for the project, named the provider and
  confirmed three points: a business account with a data processing agreement, a
  privacy notice that names the provider, no special categories of data. This is
  written into the privacy log.
- The assistant was connected after that. Earlier connections were agreed to
  without names. The page to agree names the projects that share them.

There are two more tools, `list_participants` and `list_poll_answers`. They return
the name, the reply, and the options a person chose. They never return email
addresses, other fields of a contact, remarks, numbers of guests, attendance or
personal links. Left out are anonymous polls, polls with a public link, whose
notice promises that only the organisers see the answers, and people who ever
gave an explicit consent to special categories of data for an event of the project,
also after they withdrew it.

Each retrieval is written down for a year: who, when, which tool and how many
people, without names. If it cannot be written down, there is no answer.

While the switch is on, the privacy notice of the registration of events names the
provider.

## Consequences

- One new project without an answer about its purpose stops names for the whole
  instance until it is answered.
- Instances of parties, churches and trade unions cannot use it.
- The confirmations are statements of the member. The application cannot check them.
- The REST API is not covered: an API key reads all contacts, as before.
