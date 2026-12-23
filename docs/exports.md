# Exports

Which downloads a project has depends on its export level
([configuration](configuration.md), setting `EXPORTS`; per project on the tab
"Data" of the settings).

## Numbers

Available with `summary` and `full`, to every member of the project. They name
no person.

| Where | Content |
|---|---|
| Statistics of a sent email | recipients, sent, failed, opened, clicked, unsubscribed, clicks per link |
| Overview of an event, after the invitations | replies by kind, attendance |
| Results of a date poll | invited, answered, yes, if need be and no per date |
| Statistics of a dossier | its emails, events and date polls |
| Campaign statistics of a project | the sent campaigns of the chosen period |

Each is offered as XLSX (one sheet per table) and CSV (UTF-8 with byte order
mark, comma, one file; several tables follow each other under their names).
Of an [open date poll](polls.md#open-date-polls) these numbers are only how
many answered, below five as "fewer than 5", and the chosen date, because the
answers are deleted and the file may be kept.

Text is written as text, so nothing a person typed becomes a formula. The file
name says what it holds, with the id of the item and the date of the download.
Percentages have one decimal place.

## Archive as PDF

Available with `summary` and `full`, to every member of the project. The
button "PDF" is on the statistics of a sent email, the overview of an event,
the results of a date poll and the statistics of a dossier.

The file holds the text of the email as written for an invented recipient, the
numbers of sending, replies or results, the history of an event and the
attached PDF files, page by page. The attached files and the HTML of the email
are also embedded in the PDF. It names no recipient or participant, nor who
made it.

Attached files and texts written by organisers, such as a message to
participants, are copied as they are. They can contain personal data, for
example names in an agenda or in minutes, so check them before you pass the
PDF on.

The attached files of one PDF can have at most 50 MB and 300 pages together. A
larger dossier is downloaded email by email and event by event.

The file is made for each download and not stored on the server.

## Lists of people

Only with `full`, only for instance administrators, and only after choosing
what the list is for. Each download is written to the export log.

- Participant list of an event
- Results of a date poll with the invited people
- Answers to an open date poll, with the names or initials and without email
  addresses. The first line says by when the file has to be deleted, which is
  the day on which the answers are deleted here.
- ZIP file with the data of a project ([backup](backup.md#export-of-a-project)).
  It leaves out the answers to open date polls.

The contact export of Keila is separate and does not follow these rules.
