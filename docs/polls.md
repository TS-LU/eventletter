# Date polls

Date polls help to find a date: the organisers propose up to 20 dates,
invited contacts mark each one with **Yes**, **If need be** or **No**, and the
organisers then fix the date and create the event. The design is described in
[ADR 0007](adr/0007-date-polls.md).

Date polls are being built in three steps for version 0.3.1. This page
describes what is available so far; the emails, reminders and the CSV
export follow.

## Switching polls on

Date polls are off by default. Set `POLLS_ENABLED=true` to show the menu entry
and the poll pages; while it is off, all poll pages answer "not found".

## Polls and dates

- A poll has a title, a description, an optional location, a time zone and
  a language (English, German, French or Luxembourgish, like events).
- Each proposed date has a start time and an optional end time, or covers a
  whole day. Dates are shown in the poll's time zone.
- A poll is a draft until it is opened. Open polls accept answers until they
  are closed or their closing time has passed. Closing can record the chosen
  date.

## Personal answer links

- Every invited contact gets a personal link `/p/<id>/<version>/<signature>`.
  The signature is an HMAC with a key derived from `SECRET_KEY_BASE`, built
  with the same code as the reply links of events, so links cannot be guessed.
- Opening the link only shows the page. Answers are saved with a button
  (`POST` with CSRF protection), so mail scanners that open links cannot
  answer. The link opens a session for two hours.
- Answers can be changed until the poll closes. A link can be revoked; the
  person then needs a new one.
- The same rate limits as for event links apply.

## What participants see

- Before answering, the page shows the dates and the answer buttons.
- After answering, it shows the totals per date (yes, if need be, no) and
  marks the best dates: most yes, then most yes and if need be.
- Names of other people are only shown when the organisers choose
  "show names" for the poll.

## Anonymous polls

In an anonymous poll, the system records that a person answered, but the
answers carry no link to the person. Instead they carry a ballot key, an
HMAC of the participant with the instance secret, which lets the person change
their own answers through their link. The database alone does not tell who
answered what. Anonymity can only be changed while the poll is a draft.

## Screens for organisers

The menu entry **Date polls** lists the current polls; archived polls are
on a second tab.

- **Create and edit.** The form has the title, description, location, time
  zone, the dates and the settings for answers and emails. Each date row has a
  day, a start time and an optional end time; without a start time the date
  covers the whole day. Clearing the day of a row removes that date. Dates
  that are kept keep their answers. Closed and archived polls cannot be
  edited.
- **Invitees.** Contacts are added from one or more segments, with a preview
  like for events. People who have not answered can be removed again.
- **Results.** The page shows the totals per date and highlights the best
  dates. In polls that are not anonymous it also shows each person's answers;
  in anonymous polls only whether a person has answered.
- **Close.** Choose a date and close the poll. A closed poll can still get a
  different chosen date; nobody can answer any more.
- **Create the event.** From a closed poll with a chosen date, one click
  creates a draft event with the poll's title, description, location, time
  zone, language, sender, template and signature, the time of the chosen date
  and all invited contacts. Nothing is sent: check the event and send the
  invitations from there. The poll then links to the event.
- **Archive and delete.** Closed polls can be archived. Drafts can be deleted.
