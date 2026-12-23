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
  When you turn on two-factor sign-in, ten recovery codes are shown once:
  **Download as PDF**, print them or keep them in your password manager. The
  PDF file is not encrypted, so keep it in a safe place.
  A passkey that your device stores also lets you sign in without email address
  and password.
- The **start page** of a project shows the next event with its replies, the
  three usual tasks and what happened last. On the day of an event, that event
  comes first, with **Record attendance**. The interface follows the light or
  dark setting of your device until you choose.
- What you may do depends on your role in the project: Responsible, Editing,
  Helping or Reading ([Roles](../roles.md)).
- **Search** in the side menu finds events, polls and email campaigns by
  title, subject or place.

## 2. Contacts and segments

- Import the member list from a CSV file. Import again after changes instead of
  editing by hand in two places.
- Put extra information such as board function or section into the custom data
  of a contact. Segments can filter on it.
- Name segments after the people in them, for example "Board", not after one event.
- Deleted contacts and polls stay in the [trash](../trash.md) for 30 days.

## 3. Newsletters

1. Create a campaign, write it in the editor and choose a segment.
2. Use [campaign templates](../content-templates.md) for texts you send again and again.
3. Greet by name with the buttons **First name**, **Full name** and **Email
   address** under the subject. They insert
   [placeholders](../content-templates.md#placeholders-for-the-contact) such as
   `%First name%`.
4. **Insert an event** adds an upcoming event as text
   ([details](../events.md#event-in-a-newsletter)), **Insert a poll** adds a
   poll ([details](../polls.md#poll-in-a-newsletter)). The text does not change
   when the event or poll changes later.
5. Add [PDF attachments](../campaign-attachments.md) such as an agenda.
6. Send a test email to yourself. Then choose **Send & Schedule**: an overview
   shows sender, recipients and who of the group is left out, subject, content,
   attachments and time, and warns about unknown placeholders and changed
   events or polls. If something shown there has changed in the meantime,
   nothing is sent until you have checked the marked rows and confirmed again.
7. Forgot someone? [Send the campaign to more recipients](../campaign-resend.md)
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
   A short text next to the choice says who counts as coming.
3. Use **Preview**, **Test email** and **Check before sending** before the invitations go out.
4. Send the invitations. Each person gets a personal reply link and a calendar
   file (`event.ics`). The file of a later update moves the entry, the file of a
   cancellation marks it as cancelled.
5. Follow the replies on the participant list. Reminders go out as set.
6. At the event, record the **attendance**. **Still to record** shows the
   planned people without an entry ([Attendance](../events.md#attendance)).

The event form is divided into sections with links to them. After a failed
save, a line at the top names the sections to check.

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

Names and answers are not kept for ever. Under **Project settings → Data**, the
field **Months until the names and answers of a poll are deleted** sets a period
of 1 to 120 months. New projects start with 12 months; a project that existed
before has none until you enter one. The title, the chosen date and the numbers
stay ([details](../polls.md#how-long-answers-are-kept)).

At the end of the poll page, the [change history](../polls.md#change-history)
shows what organisers did, without anything about the answers.

For date polls:

- While people answer, the page shows how many dates they have answered. Dates
  left open are saved as No.
- The poll page names the best date and
  [says why](../polls.md#why-a-date-is-the-best).
- For people who are not in your contacts, choose **Anyone with the link**
  under **Who can answer?**. You pass one link on, people answer with a name or
  initials, and only the organisers see the single answers. The project needs
  complete privacy settings with a link to the privacy policy first. The answers
  are deleted 30 days after the end unless you set another time
  ([Open date polls](../polls.md#open-date-polls)).
- Invited people can compare the dates with their own calendar, if the instance
  has this switched on and the project's privacy details are complete
  ([details](../polls.md#comparing-with-ones-own-calendar)).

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
The screens and the pages for members are available in English, German, French
and Luxembourgish; the visual email editor stays in English for Luxembourgish.

## 8. Good practice

[Tips](../tips.md) collects advice for contacts, events, privacy and the look of
your emails. In short: try everything on a test instance first, send a test
email to yourself, keep the member list in one place and write down who may see what.

## 9. Help

If something does not work, ask your administrator. They find help in the
[Troubleshooting](../troubleshooting.md) page. The newsletter editor, contacts
and forms follow the [Keila documentation](https://www.keila.io/docs/).
