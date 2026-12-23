# Tips

Practical advice for organisers and administrators, collected from running
EventLetter for a club.

## Before the first real email

- **Try everything on a test instance first.** Start with the Mailpit override
  (see [Installation](installation.md#test-instance-without-real-email)): every
  email lands in Mailpit, nothing reaches real people. Use invented contacts,
  never a copy of the member list.
- **Send a test email to yourself** from each sender and check it in a few
  mail programs, also on a phone.
- **Use a sender subdomain** such as `mail.example.org` with SPF, DKIM and
  DMARC (see [Configuration](configuration.md#sender-domain)). Set a reply-to
  address that reaches a real person.
- **Switch off self-registration** with `DISABLE_REGISTRATION=true`. The
  administrator creates the accounts of the organisers.

## Contacts and segments

- Keep the member list in one place (for example your membership software)
  and import it as CSV. Import again after changes instead of editing by hand
  in two places.
- Put extra information such as the board function or the section into the
  contact's custom data. Segments can then filter on it, for example
  "Board" or "Youth section".
- Name segments after the people in them, not after a single event. A segment
  "Board" can be used for every board meeting.
- The campaign list shows the segment and the number of recipients of every
  campaign. Check it before you press send.

## Newsletters

- **Greet by name.** Click into the subject or the text and choose **First
  name** below the subject. `Hello %First name%,` becomes `Hello,` for contacts
  without a name, so the greeting works for everyone
  ([all placeholders](content-templates.md#placeholders-for-the-contact)).

## Events

- **Start with event types.** An event type such as "Monthly meeting" or
  "General assembly" holds the reply mode, deadlines, reminders, sender and
  template. New events of that type start with these settings.
- **Choose the reply mode on purpose.** *Opt-out* means "you are expected
  unless you decline", which suits regular meetings of a small group.
  *Opt-in* and *explicit reply* suit receptions and trips where you need a
  real number. *Information only* sends no reply buttons at all.
- **Check the list before sending.** The invitation screen shows who will be
  invited. After sending, the list is fixed; people added later get their own
  invitation.
- **Use deadlines in days** ("3 days before the start"). They move with the
  event when you change its date.
- **Reminders** are sent once per rule and person. "Only people without a
  reply" avoids reminding those who already answered.
- **Recurring events** are created as drafts. Nothing is sent until you open a
  date and send its invitations, so you can still adjust each date.
- **Phone replies:** enter them on the event page. They appear in the change
  history with your name.
- **Announce an event in a newsletter** with **Insert an event** above the text of
  the campaign. Send the newsletter after the details are settled: the text
  does not follow later changes of the event.
- **Remind of a poll in a newsletter** with **Insert a poll**. The newsletter
  has no answer link; invite people to the poll itself first.
- **On the day**, open the attendance list on a phone or print it.

## Privacy

- Reply links are personal. If a link was forwarded by mistake, revoke it on
  the event page and send a new one.
- The CSV export of participants contains personal data and is limited to
  instance administrators. Delete exported files after use.
- Old message texts are deleted after `MESSAGE_RETENTION_DAYS` (30 days by
  default); counts stay.
- Back up the database and the uploads regularly and store the backups
  encrypted ([Backup and restore](backup.md)).

## Look and feel

- Set the logo, colours and fonts under **Theme** per project, or for the
  whole instance with `THEME_*` variables ([Theming](theming.md)).
- A wide logo works best as SVG or as a PNG of about 600 × 160 pixels with a
  transparent background. It must stay readable on the dark menu and on light
  public pages.
- Test the colours with the contrast check in the theme editor.

## Languages

- Each event has a language for its emails and reply page: English, German,
  French or Luxembourgish.
- Each organiser chooses the interface language in the account settings.
