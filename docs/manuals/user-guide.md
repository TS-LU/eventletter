# User guide

**English** · [Deutsch](de/benutzerhandbuch.md) · [Français](fr/guide-de-l-utilisateur.md)

For organisers who work in EventLetter: contacts, newsletters, events, date
polls and exports. Guests and members need no account; they reply through a
personal link in their email.

Other manuals: [Installation guide](installation-guide.md) ·
[Administration guide](administration-guide.md)

You can try everything in the live demo at <https://demo.eventletter.org>
(invented data only, reset every three hours).

## 1. Sign in and find your way

- Sign in with the account your administrator created. Turn on two-factor
  sign-in or a passkey under your account ([Two-factor sign-in](../two-factor.md)).
- The **start page** of a project shows the next event with its replies, the
  three usual tasks and what happened last. The interface follows the light or
  dark setting of your device until you choose.
- What you may do depends on your role in the project: Responsible, Editing,
  Helping or Reading ([Roles](../roles.md)).

## 2. Contacts and segments

- Import the member list from a CSV file. Import again after changes instead of
  editing by hand in two places.
- Put extra information such as board function or section into the custom data
  of a contact. Segments can filter on it.
- Name segments after the people in them, for example "Board", not after one event.
- Deleted contacts stay in the [trash](../trash.md) for 30 days.

## 3. Newsletters

1. Create a campaign, write it in the editor and choose a segment.
2. Use [campaign templates](../content-templates.md) for texts you send again and again.
3. Add [PDF attachments](../campaign-attachments.md) such as an agenda.
4. Check the segment and the number of recipients in the campaign list, send a
   test email to yourself, then send or schedule.
5. Forgot someone? [Send the campaign to more recipients](../campaign-resend.md)
   afterwards; people who got it already are left out.

[Dossiers](../dossiers.md) collect emails, events and polls that belong together,
for example everything about one general assembly.

## 4. Events

An event has a type, a date, a place, a reply mode and invitations
([Events](../events.md)).

1. Start with an **event type** such as "Monthly meeting". It holds the reply
   mode, deadlines, reminders, sender and template for new events.
2. Choose the reply mode on purpose: *opt-out* (expected unless declined) suits
   regular meetings, *opt-in* and *explicit reply* suit receptions and trips.
3. Use **Preview**, **Test email** and **Check before sending** before the invitations go out.
4. Send the invitations. Each person gets a personal reply link.
5. Follow the replies on the participant list. Reminders go out as set.
6. At the event, record the **attendance**.

Also available: [open registration](../events.md#open-registration) with
confirmation by email, limited places, guests and a waiting list, recurring
events, and a message to participants.

## 5. Date polls, votes, choices and helper lists

[Polls](../polls.md) ask invited contacts a question. The kind is chosen once:

| Kind | Use it to |
|---|---|
| Date poll | Find a date: Yes, If need be (can be switched off) or No for up to 20 dates |
| Vote | Collect yes, no or abstain |
| Choice | Let people pick one or several texts |
| Helper list | Sign up for tasks or shifts with a limited number of places |

Invitations, personal links, reminders, closing and archiving work the same
for all four. Polls can be anonymous: the result then appears only after closing
and from three answers on, and places cannot be limited. Results can be exported
as CSV.

For date polls:

- While people answer, the page shows how many dates they have answered. Dates
  left open are saved as No.
- The poll page names the best date and
  [says why](../polls.md#why-a-date-is-the-best).

For all four kinds:

- **Link to the online meeting** goes into the emails and the calendar file.
  Events have the same field ([Online meeting](../events.md#online-meeting)).
- **Email the organisers about new answers** tells the people responsible for
  the project, at most once an hour
  ([details](../polls.md#email-about-new-answers)).

## 6. Exports and reports

[Exports](../exports.md) give numbers as CSV and XLSX and the archive as PDF.
Lists of people are available only where the instance and the project allow
them, and are recorded in the export log.

## 7. Your look and language

Administrators set logo, colours and fonts per project ([Theming](../theming.md)).
The screens are available in English, German and French; pages for members also
in Luxembourgish.

## 8. Good practice

[Tips](../tips.md) collects advice for contacts, events, privacy and the look of
your emails. In short: try everything on a test instance first, send a test
email to yourself, keep the member list in one place and write down who may see what.

## 9. Help

If something does not work, ask your administrator. They find help in the
[Troubleshooting](../troubleshooting.md) page. The newsletter editor, contacts
and forms follow the [Keila documentation](https://www.keila.io/docs/).
