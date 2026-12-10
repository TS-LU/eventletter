# 0010. Content templates for campaigns and events

- Status: Accepted
- Date: 2026-12-10

## Context

Clubs send the same kinds of mail again and again: the invitation to the
general meeting, the committee, the new year gathering. Today the only way to
keep such a text is a draft campaign that is duplicated for each use. These
drafts sit between the real campaigns, carry a marker in the subject
("TEMPLATE ... [DATE]") and can be sent by mistake. Events have the same need:
a meeting with a fixed title, place, length, invitation text and PDF should be
created with a date and nothing else.

The word "template" is also taken. In Keila, a *template* is the layout of an
email (header, footer, styles, content slots), written in HTML or MJML. People
mix up the layout with a reusable text.

Two items on the roadmap belong together: reusable content ("templates with
content") and creating layouts without writing HTML ("email templates without
HTML").

Constraints: ADR 0008 (own module, own tables, minimal hooks into Keila files),
ADR 0005 (PDF files live in one private store), organisers are volunteers
without technical background.

## Options

1. **Flag on campaigns** ("is template"), hidden from the campaign list.
   Smallest code. But the campaign list, scheduler, statistics and API all
   read campaigns; each would have to learn to ignore the flag. Every Keila
   update that adds a campaign query can break it silently.
2. **Own table for templates** with the content stored as a snapshot.
   More code in our module, nothing in Keila's tables or queries changes.
3. **Keep duplicating drafts**, only with a naming rule. No work, but it is
   today's problem.

## Decision

Option 2. One feature, three parts, shipped in this order.

### Part 1: content templates for campaigns

- New table `content_templates`: project, kind (`campaign` or `event`),
  name, description, payload (JSON), timestamps. One module
  `Keila.ContentTemplates`, own Gettext domain `eventletter`.
- A campaign template stores what a campaign has: subject, preview text,
  editor type and content (text, block, Markdown, MJML or HTML as the campaign
  has it), layout, sender, segment and campaign settings. It stores no dates,
  no send state and no recipients.
- Own area "Templates" in the project menu, next to Campaigns: list, create
  from scratch, edit, rename, duplicate, delete. Editing a template opens the
  same editor as for a campaign.
- "New campaign from template" creates an ordinary campaign through Keila's
  own create function with the copied fields and opens it in Keila's editor.
  From then on it is a normal campaign; later changes to the template do not
  reach it.
- "Save as template" on a campaign (hook: one button in the campaign editor).
- Placeholders such as `[DATE]` in a subject or text are plain text. The send
  check of ADR 0009 warns when a square-bracket placeholder is still in the
  subject or text.
- PDF files: a template can carry files. They are copied to the new campaign
  when it is created from the template. The store `events_attachments` gets a
  third owner column `content_template_id`; the check constraint allows
  exactly one owner.

- REST API: `POST /api/v1/campaigns/:id/actions/clone` duplicates a campaign
  with its PDF files, in the style of the existing `actions/send` and
  `actions/schedule`. The body may set `subject`, `segment_id` and
  `sender_id` for the copy (for example a resend to one contact). It uses
  Keila's own clone function, which already copies the files in the web
  interface, so the API and the interface behave the same. The endpoint is
  small and independent: it can ship before the rest of part 1. Later, the
  create call of the API accepts a `template_id`.

### Part 2: event templates

- Same table, kind `event`. The payload holds title, description, place,
  invitation text, signature, start time, duration (minutes), all-day flag,
  reply mode and deadline offset, language, event type, sender, layout,
  segment suggested for the invitation, and the PDF files.
  It holds no calendar date.
- "New event from template" asks for the date and creates a draft event
  through the existing events function; invitees are not added and nothing is
  sent. The change history of the event records "created from template X".
- "Save as template" on an event.
- Event types stay as they are: they set defaults for a kind of event (reply
  mode, language, sender). A template adds the concrete content.

### Part 3: layouts without HTML

- Keila's "Templates" are shown to users as **Layouts** (menu and headings,
  through our own Gettext domain; Keila's code and API keep the name
  "template").
- A form creates a new layout from an existing one: name, header text, logo
  line, signature and the default texts of the content slots, with a preview.
  The result is an ordinary Keila template, so campaigns and events keep using
  it as before. Writing HTML stays possible for those who want it.

### Existing drafts

A generic tool converts drafts into templates, so no club-specific data goes
into code or into schema migrations:

- Screen "Create templates from drafts": the organiser ticks unsent draft
  campaigns, optionally removes a name prefix, and the drafts become templates.
  The drafts are then deleted only if the organiser chooses so.
- The same as a Mix task for operators: `mix eventletter.templates.from_drafts
  --project ID --prefix PREFIX` (dry run by default).

### Access and limits

Every organiser of the project can use and change templates, as for campaigns.
Up to 200 templates per project and 5 files of 10 MB each per template, the
limits of ADR 0005.

## Consequences

- Reusable texts leave the campaign list; a draft in that list is a real
  campaign again.
- Nothing in Keila's schemas, queries or API changes. Keila files touched:
  the project menu (entry and rename to "Layouts"), two buttons ("Save as
  template") and the campaign "new" page (link). Each is a marked hook listed
  in `docs/upstream.md`.
- Copying instead of linking means a corrected template does not change
  campaigns already created from it. That is intended: a sent or prepared
  mail must not change under the organiser's hands.
- Attachments are stored once per use (copied rows and files). Disk use grows
  with the number of campaigns, within the existing limits.
- "Layouts" in the interface differs from Keila's documentation, which says
  "templates". The Eventletter docs explain it once.
- Words: "Templates" for the reusable texts and "Layouts" for Keila's
  templates (German: "Vorlagen" and "Layouts"), as confirmed by the
  maintainer.

## Steps

1. Part 1 with the campaign screens, "Save as template", draft conversion.
2. Part 2 with event templates.
3. Part 3 with the layout form and the menu rename.

Each step is its own release-ready PR; priority and version are set by the
maintainer.
