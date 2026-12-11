# 0004. Theming

- Status: Accepted
- Date: 2026-12-10

## Context

Organisations running EventLetter want the interface and the public pages to
follow their own visual identity: logo, colours and fonts. Keila only offers a
colour for public forms. The Keila logo and name are not part of this fork, and
the default must stay neutral so that other organisations can use it without
changes.

## Decision

### What can be configured

- **Logo:** one image, used in the menu, on public pages and in the page
  header. SVG or PNG, at most 500 KB.
- **Accent colour** and a **text colour on accent**, checked for sufficient
  contrast when saved. A second, darker accent for text on white.
- **Fonts:** a heading font and a body font from a short list of system font
  stacks. Custom web fonts are an uploaded file per instance (WOFF2), never
  loaded from a third-party host.
- **Name shown in the footer and in page titles** (default: "EventLetter").

### Where it applies

- Public pages: forms, confirmation, unsubscribe, event reply pages, errors.
- The admin interface: menu, buttons and links use the accent colour.
- Emails are not covered. They use Keila templates and styles, chosen per
  project.

### Scope

Settings exist per instance (defaults, set by the operator) and can be
overridden per project, so that one installation can serve several
organisations. A project without its own settings uses the instance values,
and without those the neutral defaults.

### Technical approach

- A new table `theme_settings` (instance or project, values above). Existing
  Keila tables are not changed.
- Colours and fonts are applied as CSS custom properties in the layouts, set
  inline on the root element. No user-supplied CSS and no custom HTML are
  accepted, so there is no injection surface.
- The logo and font files are stored privately in the database and served from
  a dedicated, cached route with a content type check and
  `X-Content-Type-Options: nosniff`. SVG files are sanitised on upload or
  rendered only through an `img` tag.
- Defaults are the current neutral EventLetter values. Without settings the
  pages look exactly as before.
- Settings are edited by project admins under "Settings", with a live
  preview. The operator sets instance defaults through environment variables.

## Options not chosen

- **Free CSS per project:** flexible, but risky and hard to keep working across
  upgrades.
- **Build-time theme files:** needs a rebuild and a custom image for every
  organisation, which defeats the purpose of one shared image.
- **Loading fonts and logo from a CDN:** third-party requests on public pages
  conflict with the privacy principle of the project.

## Consequences

- Layouts must use the CSS variables everywhere. A test fails if a template
  contains a hard-coded brand colour.
- Contrast is checked when saving, so organisations cannot make pages
  unreadable by accident.
- Rotating the theme does not affect emails already sent.
