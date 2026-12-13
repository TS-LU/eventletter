# Dossiers

A dossier collects what belongs together: emails, events and date polls, for
example everything about one general assembly. An item can be in several
dossiers. Design: [ADR 0016](adr/0016-campaign-groups.md) and
[ADR 0023](adr/0023-dossiers-with-events-and-polls.md) (internally the tables
and modules are still called campaign groups).

## Create a dossier

**Dossiers** in the menu, below the overview. Enter a name and choose
**Create dossier**. Names are unique per project.

## Put items into a dossier

The forms for emails, events and date polls have **Dossiers**: tick the ones
the item belongs to, or choose **New dossier** and enter a name. For an email
that already exists, this is in the **Settings** of the editor and is stored
when you confirm the dialog.

From the other side: open the dossier. On the tabs for emails, events and
date polls, tick what belongs to it and choose **Save selection**.

A copy of a campaign is not in any dossier. Add it on purpose.

## Find the campaigns of a dossier

The campaign list shows the dossiers of every campaign under its subject; each
name opens the dossier. A row of links above the list has **All campaigns**
and one link per dossier. The link of a dossier adds `?dossier=<id>` to the address of the campaign list.

## Statistics of a dossier

The page of a dossier adds up all sent campaigns of the dossier:

- sent, opened, clicked, unsubscribed and failed emails,
- rates based on the sent emails,
- the open and click rates per month, when the campaigns were sent in more
  than one month,
- one row per campaign with a link to its own statistics.

Opens are not reliable: some email apps load images in advance, others block
them. Clicks are more reliable. Campaigns with "do not track" have no opens
and clicks and are left out of these rates. Hard bounces and complaints are
only reported by Amazon SES; with SMTP senders they show as not available. A
campaign in several dossiers counts in each of them.

## Statistics of the project and of the instance

**Newsletter → Campaign statistics** adds up all campaigns of the project
sent in the last 30 days, the last 12 months or ever, in the same way.

Administrators find **Instance statistics** under **Account and info →
Administration** in the menu: one row per project with the number of campaigns, sent emails and
rates. The page shows only numbers, no people and no campaign titles.

## Rename or delete a dossier

On the page of the dossier. Deleting a dossier keeps its campaigns, and the
dossier does not go to the trash.

## Trash

A deleted campaign keeps its dossiers in the trash. When it is restored, it
is in its dossiers again, except dossiers that were deleted in the meantime.
