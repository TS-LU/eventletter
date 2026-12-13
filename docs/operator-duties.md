# What you remain responsible for

EventLetter is software. Whoever runs an instance decides why and how personal
data are processed in it and is usually the controller for these data. In the
European Union that is the person or organisation named in the General Data
Protection Regulation (GDPR), Article 4 (7). The people who wrote the software
are not. EventLetter makes the careful way the default, but it cannot take
these duties from you.

This page is a list for orientation. It is not legal advice, and what applies
to you depends on your organisation and your country. The texts of the privacy
notices in EventLetter are not legal advice either; have them checked for your
organisation before you open a public registration.
EventLetter makes no claim that an instance complies with the GDPR, and no
authority has approved the software.

## Typical duties of an operator

- **Record of processing activities** (Article 30). Write down which data you
  process, why, who receives them and when they are deleted. The settings under
  **Privacy** and the contact groups help you to fill it in.
- **Contracts with processors** (Article 28). The hosting of the server and the
  service that sends your emails process data for you. You need a contract
  with each of them.
- **Assessment of the risks** (Article 35) where your processing needs one, for
  example because you process special categories of data on a large scale.
- **Your own privacy policy and information to participants** (Articles 13 and
  14). The public registration names the controller and links your policy. Enter
  both under **Settings**, **Privacy** of the project.
- **Security of the server** (Article 32): updates, backups, access rights,
  encryption and a plan for a data breach.
- **Outside the European Union.** If you offer events to people in the Union,
  the GDPR may apply to you as well (Article 3 (2)), and you may have to name a
  representative in the Union (Article 27).

## What EventLetter does for you

- A project can open a public registration only when it names the controller,
  the supervisory authority and the purpose of the organisation. These
  protections have no switch.
- For a political, religious, ideological, trade union or other special
  purpose, the form asks for an explicit consent that is never pre-ticked and
  can be withdrawn.
- Registrations are deleted after a retention period, 3 months by default.
  This is a default of the product, not a legal period; a longer time needs a
  written reason.
- Public pages carry no tracking and link to the source code of the running
  version (AGPL-3.0 section 13).

Details: [Events](events.md), [ADR 0032](adr/0032-privacy-by-default.md).

## Important notes before the start

The first administrator of an instance sees the page **Important notes before
the start** after signing in. It has to be read to the end and acknowledged
once ("I have taken note of these notes"); the instance then works as usual.
The notes repeat the list above in short form. They are information and add no
terms of use: they do not limit the rights under the AGPL. The acknowledgement
is stored with the version of the text, a hash of the text, the time and the
account. Administrators can read the notes again on the page **Licence and
notices**. A new version of the text is shown once more.

The demo instance does not show the page.

## Your own terms of use

If you want people to accept terms of use of your own when they create an
account, write them as a Markdown file and set `TERMS_FILE` to its path. With
the compose file in `deploy/`, put the file at `terms/terms.md` next to
`compose.yaml`; it is mounted read-only.

- The registration form then shows the text in a scroll area and asks for a
  tick before the account is created. The tick is checked on the server, and
  the version and hash of the text, the time and the account are stored.
- Without the file there is no such step.
- The text is yours. EventLetter provides the technique only and adds no
  terms. Do not copy terms of another organisation; ask a lawyer.
- A changed text is shown to people who register afterwards. Existing accounts
  are not asked again.
- Public registration for events needs no terms and no "accept": a person who
  registers for an event only gets the privacy notice.

The scroll area can be reached with the keyboard, a link "Jump to the end of
the text" skips the scrolling, and the tick is available at once if the text
fits on the screen or the browser does not run scripts.
