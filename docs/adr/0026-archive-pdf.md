# 0026. Archive as PDF

- Status: Accepted
- Date: 2026-12-12

## Context

Clubs, companies and teams have to show later what they sent and what came
back: the text of an invitation, when it went to how many people, the files
that came with it, the result of a date poll. A table of numbers (ADR 0025)
does not hold that, and a screenshot of a page is no record.

## Options

1. **Chromium in the image** (ChromicPDF) or a second service (Gotenberg).
   Looks exactly like the HTML email, but the image grows by hundreds of
   megabytes or the operator runs one more container.
2. **Typst as a native library** (`typst` from Hex, Apache-2.0). Small and
   fast, can embed files and show the pages of PDF files. It cannot show HTML.

## Decision

Option 2.

- One PDF per sent email, event, date poll or dossier: a cover, the text of
  the email, the numbers of sending, replies, results and history, then the
  attached PDF files page by page. The attached files and the HTML of the
  email are also embedded in the PDF as files of their own.
- The email appears as text. Images show their description, links their
  address. Nothing is loaded from the network.
- The text is written for an invented recipient, never for a real one. The
  document names no recipient or participant, nor who made it. Changes of
  single replies are counted, not listed. Attached files are taken as they are
  and can contain personal data.
- The attached files of one PDF have a limit of 50 MB and 300 pages together.
  The library runs on the schedulers for long work (dirty NIF).
- The export level applies (ADR 0025): `off` has no PDF.
- The file is made for the download and not stored.
- Keila's code is only called, not changed. The module is `Keila.Archive`.

The layout is the fixed file `priv/typst/archive.typ`. The library treats its
input as an Elixir template, so nothing from the database is ever put into
that input: all values go in as a separate JSON file and reach the page as
plain strings.

The version of `typst` is pinned. Newer releases need a newer loader for
native libraries than `mjml` allows. The library is downloaded precompiled
when the image is built, and checked against the checksums in the Hex package.

## Consequences

- The image grows by the library and its fonts.
- A character that none of the bundled fonts has, for example most emoji, is
  missing in the PDF. It is still in the embedded HTML.
- The emails of an event are written from the event as it is now, not from a
  stored copy of what went out.
- Lists of recipients and participants in the PDF are not part of this step.
