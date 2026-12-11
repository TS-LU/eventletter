# 0016. Campaign groups

- Status: Accepted
- Date: 2026-12-11

UI name: **Dossier** (English, German and French) since before the release
of 0.3.8. Tables, modules and this ADR keep the internal name campaign
groups; routes are `/projects/:project_id/dossiers` and the campaign list
filter is `?dossier=`. An extension to events and date polls is planned for
0.3.12.

## Context

Keila shows campaigns as one flat list per project, newest first, with
statistics only per campaign. Clubs send the same kind of campaign many times
(the monthly newsletter, invitations to the general assembly, messages of the
youth section) and want to find them again and see how a series of campaigns
does as a whole. Projects are not a solution, because contacts, senders and
layouts are separate per project.

Constraints: ADR 0008 (own modules, few and marked changes to Keila files),
no change to Keila's campaign table, migrations only add.

## Options

1. **A group column on the campaign:** one group per campaign, simple, but it
   changes Keila's table and its changesets.
2. **Own tables with a link table:** `campaign_groups` and
   `campaign_group_members`. A campaign can be in several groups, like a
   label. Keila's code stays unchanged except for the campaign list.
3. **Folders with nesting:** closest to other newsletter tools, but more user
   interface than the clubs need.

## Decision

Option 2.

- `campaign_groups`: project, name (unique per project, case does not
  matter), position. `campaign_group_members`: group and campaign, unique
  together, both with `on_delete: :delete_all`.
- A campaign can be in several groups. The statistics of a group count it in
  every group it belongs to.
- Linking checks that the group and the campaign belong to the current
  project; campaigns of other projects are ignored. The group is looked up
  with the project of the request, so a group of another project answers
  404.
- Keila files: the campaign list gets a filter by group (`?group=`) and the
  groups of each campaign as labels (one marked call in
  `CampaignController.index/2`, two marked component calls in
  `campaign/index.html.heex`).
- Deleting a group keeps its campaigns. Groups do not go to the trash (ADR
  0015). A campaign in the trash keeps its group links; on restore, links to
  groups deleted in the meantime are left out.
- Copying a campaign (interface or `actions/clone`) does not copy its groups.
  The copy is a new draft and is added to a group on purpose.
- Statistics per group, per project and for administrators across projects
  follow in their own pull requests and add up Keila's numbers per campaign.

## Consequences

- No API for groups yet. It can follow later in the style of ADR 0012.
- The campaign list loads the groups of the shown campaigns with one extra
  query.
