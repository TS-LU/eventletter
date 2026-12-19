# Theming

Logo, colours, fonts and display name of the interface and the public pages
can follow the identity of an organisation. The design is described in
[ADR 0004](adr/0004-theming.md).

A theme is resolved in three steps:

1. the settings of the project,
2. the instance values set by the operator,
3. the neutral EventLetter defaults.

Without any settings, the pages show the default EventLetter brand: the
EventLetter mark (a tile with an envelope flap and two agenda lines), the name
"EventLetter". Public pages then end with a small line with the mark, the name
and a link to the source code. As soon as a project or the instance sets its
own name or logo, only the link remains: the AGPL asks to offer the source
code to everybody who uses the pages (see `SOURCE_CODE_URL` in
[configuration.md](configuration.md)). The notice that EventLetter is based
on Keila is on the page "Licence and notices" under "Account and info".

Uploaded logos keep their proportions: they get a fixed height and at most a
certain width. On the sign-in pages the logo stands in the panel on the left
(in a header on phones and tablets) and replaces the name.

## What a theme covers

- The admin interface: menu, buttons, links and focus colours.
- Public pages: sign-up forms, confirmation and unsubscribe pages, event reply
  pages and error pages.
- Emails are not covered. Newsletters and event emails use Keila templates,
  chosen per campaign or event. Event emails can take their colours from the
  template, see [Events](events.md#email-templates-and-signature).

## Project theme

Open **Theme** in the project menu. The page shows a live preview.

| Setting | Notes |
|---|---|
| Name | Shown in the menu, the footer and page titles. At most 60 characters |
| Accent colour | Buttons, links and highlights, as `#rrggbb` |
| Dark accent | Buttons and accent text on white. Left empty, it is derived from the accent colour |
| Text on accent | Text on buttons and other accent surfaces |
| Heading font, body font | Inter, system sans-serif, humanist sans-serif, serif, or the instance fonts |
| Logo | PNG or SVG, at most 500 KB |

Colours are checked when saving. The text colour needs a contrast ratio of at
least 3:1 against the dark accent, and the dark accent at least 3:1 against
white (WCAG AA for large text and interface components). Settings that would make pages hard to read are
refused.

No CSS or HTML can be entered. Colours and fonts are set as CSS custom
properties from validated values only.

## Instance theme

The operator sets defaults for all projects with environment variables, see
[Configuration](configuration.md#theme). Projects without their own settings
use these values.

Fonts are never loaded from a third-party host. An instance can provide its
own font files (WOFF2) and logo through files mounted into the container.
They are served from the instance itself.
