# 0017. Visual email editor and a fill-in mode for phones

- Status: Accepted
- Date: 2026-12-11

## Context

Campaigns are written in one of Keila's editors: Markdown, the block editor
(columns, images, buttons, colours) or MJML code. Organisers without
technical knowledge want to lay out an email by drag and drop, with the
colours, fonts and logo of their club, and without being able to break the
layout. They also want to write or change a campaign on a phone.

Keila issue 288 asks for a GrapesJS MJML editor. It is a request, without a
statement of the maintainers, a branch or a pull request (checked
2026-12-11). Keila's releases and roadmap name no drag-and-drop email editor.

Constraints: ADR 0008 (own modules, few and marked changes to Keila files),
licences compatible with the AGPL, no editor loaded from a third party,
emails must render in common mail clients.

## Options

1. **Wait for Keila.** No work, but no date and no sign that it is built.
2. **GrapesJS with the MJML plugin** (BSD-3-Clause, active; grapesjs 0.23.9
   of 2026-11-03, grapesjs-mjml 1.0.8 of 2026-03-13) as a second view of
   Keila's MJML campaigns. The stored format stays MJML, rendered by Keila as
   today.
3. **Easy Email** (MIT, MJML): needs React 18; React 19 only in a paid
   version.
4. **EmailBuilder.js, Maily** (MIT): own JSON or HTML format next to Keila's,
   young (0.0.x, 0.3.x).
5. **Unlayer, Beefree:** the editor loads from the vendor and needs a paid
   plan. Excluded.

GrapesJS does not work well on phones: its touch plugin had its last release
in 2018 and drag and drop on a small screen is hard to use.

## Decision

Option 2 for large screens, plus an own fill-in mode for phones.

- **Visual mode for MJML campaigns:** GrapesJS with grapesjs-mjml in an own
  JavaScript module and one marked hook in the campaign editor. The campaign
  stays of type MJML; GrapesJS reads and writes the MJML. No database change.
- **Club blocks instead of free design:** blocks for heading, text, image,
  button, two columns, event box and signature use the colours, fonts and
  logo of the instance and project theme (ADR 0004). Header and footer of a
  layout are locked. Images go to Keila's file storage.
- **Code view for everyone:** every user can switch a visual campaign to
  the MJML code view and back. Decided by the maintainer on 2026-12-11.
- **Fill-in mode for phones:** a form instead of a canvas. It lists the
  editable parts of the email in order (text, image, button) with a small
  text editor (bold, italic, link, list) based on TipTap (MIT), a photo
  upload from the phone, a preview in phone width and the test email. It
  opens on small screens and can be chosen on large ones. New parts are
  added from the same club blocks; moving and removing works with buttons
  instead of drag and drop. It writes the same MJML.
- Campaigns that were written as MJML code by hand open in the code view
  only, so that the visual mode does not reformat them.

## Consequences

- Organisers lay out emails in the club look without HTML or MJML, on a
  computer by drag and drop and on a phone through a form.
- The JavaScript bundle grows; GrapesJS is loaded only in the campaign
  editor.
- The browser preview of GrapesJS (mjml-browser) and Keila's MJML renderer
  can differ in details. The send check and the test email stay the
  reference.
- grapesjs-preset-newsletter has had no release since June 2023 and is not
  used; the club blocks are our own.
- If Keila ships its own visual editor later, we compare and decide again.
