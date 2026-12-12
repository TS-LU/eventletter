# 0023. Events and date polls in dossiers

- Status: Accepted
- Date: 2026-12-12

## Context

A dossier (ADR 0016) collects the campaigns of one topic. A topic such as the
general assembly also has an event and often a date poll. The roadmap (0.3.12)
asks for all of them in one dossier, with a timeline of emails and dates and a
tab for each kind.

## Options

1. **One link table with a kind column.** One table for everything, but no
   foreign keys, so deleted items leave links behind.
2. **A link table for each kind:** `campaign_group_events` and
   `campaign_group_polls`, built like `campaign_group_members`.
3. **A dossier column on events and polls.** Simple, but an item can then be in
   only one dossier, unlike a campaign.

## Decision

Option 2.

- `campaign_group_events` and `campaign_group_polls`: dossier and item, unique
  together, both with `on_delete: :delete_all`.
- Linking checks that the dossier and the item belong to the same project.
- Events and date polls are chosen on the page of the dossier, as campaigns
  are. The event and poll pages stay as they are.
- The page of a dossier has the tabs "Timeline", "Emails", "Events", "Date
  polls" and "Settings". The timeline lists, newest first: sent and draft
  campaigns, the invitations and the date of each event, the start and the
  end of each date poll.
- The trash (ADR 0015) keeps the links of a deleted draft event or draft poll,
  as it does for campaigns.
- The page of a dossier has a tab "Statistics": campaigns as before, the first
  seven days, clicks per link, events and date polls. The list of dossiers
  compares them. Statistics stay sums and rates; no profiles of single people
  are built.

## Consequences

- Occurrences of a series are linked one by one.
- Copies of events and polls are in no dossier, as with campaigns.
