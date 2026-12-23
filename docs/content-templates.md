# Campaign templates

Campaign templates keep texts that you send again and again: the invitation
to the general meeting, the committee meeting, the new year gathering. They
are kept apart from the campaign list, so a draft in that list is always a
real campaign. The design is described in
[ADR 0010](adr/0010-content-templates.md).

In EventLetter, a *campaign template* holds the content of a campaign. The
*layout* of an email (header, footer, styles) is what Keila calls a
"template"; it is chosen in the campaign settings as before.

## What a template keeps

Subject, preview text, the text in the form of its editor (Markdown, block,
plain text, MJML or HTML), layout, sender, segment, the campaign settings and
PDF files (up to 5 files and 10 MB together, as for campaigns). It keeps no
dates, no send state and no recipients.

## In four steps

1. **Create.** Open **Campaign templates** in the project menu and choose
   **Create template**. Give it a name, a subject and an editor. Or open an
   existing campaign and choose **Save as template**: its current content,
   including changes not saved yet, becomes a new template named after the
   subject. The campaign itself stays unchanged.
2. **Edit.** The template opens in the same editor as a campaign, with the
   same settings. Use placeholders such as `[DATE]` for the parts that change
   each time.
3. **Use.** In the list, choose **New campaign** on a template. EventLetter
   creates an ordinary draft campaign with the copied content and opens it.
   Replace the placeholders, check segment and sender, then send as usual.
4. **Maintain.** **Duplicate** makes a copy to start a variant, **Delete**
   removes a template.

## Turning existing drafts into templates

If you kept reusable texts as draft campaigns, for example with a marker such
as "TEMPLATE" in the subject, choose **From drafts** in **Campaign
templates**. Enter the marker as prefix and choose **Filter**: the matching
unsent drafts are ticked and you see the name each template will get. The
prefix is removed from name and subject. Tick **Delete the drafts
afterwards** to remove the drafts once their templates exist.

Operators can do the same from the command line. In the Docker image:

```sh
docker compose exec app /opt/app/bin/keila rpc \
  'Keila.ContentTemplates.FromDrafts.cli(["--project", "np_...", "--prefix", "TEMPLATE"])'
```

This only lists the drafts. Add `"--apply"` to create the templates and
`"--delete"` to delete the drafts afterwards. From a source checkout, the
same works as `mix eventletter.templates.from_drafts --project np_...
--prefix TEMPLATE [--apply] [--delete]`.

## Placeholders

Text in square brackets and capital letters, such as `[DATE]` or `[LIEU]`,
counts as a placeholder. When one is still in the subject or text of a
campaign, the send and schedule dialogs show a warning with the list.

## Placeholders for the contact

In campaigns and campaign templates, these words are replaced with the data of
each contact. The buttons under the subject insert them at the cursor, in the
language of the interface:

| | English | German | French | Luxembourgish |
|---|---|---|---|---|
| First name | `%First name%` | `%Vorname%` | `%Prénom%` | `%Virnumm%` |
| First and last name | `%Name%` | `%Name%` | `%Nom complet%` or `%Nom%` | `%Numm%` |
| Email address | `%Email%` | `%E-Mail%` | `%E-mail%` | `%E-Mail%` |

- Every spelling works in every language, in upper or lower case.
- If a contact has no name, the placeholder is left out with the space before
  it: `Hello %First name%,` becomes `Hello,`. At the start of a line, heading,
  list item or bold text, the comma after it goes as well. If only the last
  name is known, `%Name%` shows it.
- The preview shows a sample contact, Jane Doe. The public page of a campaign
  has no contact: placeholders are left out there, as for a contact without a
  name.
- They work in the subject and the text. They do not work in the preview text
  or in the header and signature of a layout. The send and schedule dialogs
  name unknown placeholders and those in the preview text.
- Liquid such as `{{ contact.first_name | default: "there" }}` still works and
  can do more, for example with your own contact data.

## Good to know

- Files are copied too: a new campaign gets its own copies of the template's
  files, and "Save as template" copies the campaign's files into the
  template. Removing a file from one does not remove it from the other.
- A campaign made from a template is a copy. Later changes to the template
  do not change it, and changes to the campaign do not change the template.
- If the sender, segment or layout of a template has been deleted in the
  meantime, the new campaign is created without it; choose one in its
  settings.
- Every organiser of the project can use and change its templates. A project
  can have up to 200 templates.

# Event templates

Event templates keep everything of a recurring meeting except the date:
title, description, place, link, invitation text, signature, start time,
duration or all day, reply mode, reply deadline (as days before the start),
places, language, event type, sender, layout and PDF files. They are found
under **Events**, **Event templates**.

## In three steps

1. **Create.** Choose **Create template** and fill in the form, or open an
   existing event, also one that took place already, and choose **Save as
   template**. Time, duration and deadlines are taken over relative to the
   date.
2. **Use.** In the list, choose a date on a template and **New event**.
   EventLetter creates a draft event at the template's start time on that
   date, with its own copies of the files. The change history of the event
   names the template. Invitees are not added and nothing is sent.
3. **Invite.** Check the draft, add invitees and send the invitations from
   the event page as usual.

Event types stay as they are: they set defaults for a kind of event (reply
mode, language, sender, reminders). A template adds the concrete content;
its values win where both set one. The access code of an event is not kept
in a template, so each event gets its own.

# Layouts

What Keila calls *templates* is shown as **Layouts** in EventLetter: the
frame around every email with colours, fonts, header and signature. Keila's
own documentation and the REST API still say "template"; it is the same thing.
*Templates* in EventLetter are the reusable texts described above.

## A new layout without HTML

Under **Layouts**, choose **New layout without HTML** (or **New layout from
this one** on an existing layout).

1. **Start from** a layout: the classic default layout or one of the
   project's layouts. Colours and fonts are taken from it.
2. Give the new layout a **name**.
3. For a classic layout, fill in what should appear on every email:
   - **Logo**: a link to an image, starting with `https://`. It is shown
     centred at the top.
   - **Header**: a line or two above the text, for example the name of the
     club. Markdown works, and so do placeholders such as
     `{{ contact.first_name }}`.
   - **Signature**: the text below every email. Keep the line with
     `{{ unsubscribe_link }}`, so that recipients can unsubscribe.

   For an HTML, MJML or text layout, the form shows the default texts of its
   content slots instead; header and signature are part of its code there.
4. The preview on the right follows every change. **Create layout** saves the
   layout and opens it in the layout editor, where colours and fonts can be
   changed.

The new layout is an ordinary layout: campaigns, campaign templates and
events choose it as before. Header and logo of a classic layout can be
changed later in the layout editor, under **Settings**. They appear in
Markdown and block campaigns; writing HTML or MJML yourself stays possible.
