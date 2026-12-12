# 0022. Assistants for new emails and events

- Status: Accepted
- Date: 2026-12-12

## Context

A new email or event starts with a long form. People who send a few times a
year do not know which fields matter. The roadmap (0.3.11) asks for
assistants: a few steps with a progress bar, back at any time, the draft saved
after each step, defaults from the project settings (ADR 0019), and "All
options" for the existing forms. It must work on a phone, a tablet and a
computer.

## Options

1. **A LiveView that keeps the answers until the end.** Smooth, but the
   answers are lost when the connection drops, and it needs its own save at
   the end.
2. **Plain pages, one per step, on the real draft.** The first step creates the
   draft, each further step saves it. No new tables, works without JavaScript,
   and the existing pages show the same draft at any time.
3. **Change the existing forms into tabs or steps.** Large changes to Keila
   files, and the full forms are lost for those who know them.

## Decision

Option 2, in own controllers and templates. The full forms stay the default;
the pages "New email" and "New event" link to the assistant.

- **Email:** start (subject, how to write, layout), recipients and sender,
  content (opens the editor, which links back), check. Testing and sending
  stay in the editor; the assistant sends nothing itself.
- **Event:** what and when (type, title, date, place), replies (mode, deadline,
  places), invitation (sender, language, template, text), check. Inviting stays
  on the page of the event.
- Each step is a normal address with the draft in it. Steps can be opened again
  in any order once the draft exists. Emails that are sent or scheduled and
  events that are invited are not changed by the assistant.
- "All options" on every step opens the existing form of the same draft.

The assistant for date polls follows with 0.4.0.

## Consequences

Each field that becomes required in Keila must be asked in an early step. The
editor gets one link back to the assistant, which appears only when the editor
was opened from it (`?assistant=1`); this is the only change to a Keila
screen besides the links on the "new" pages.
