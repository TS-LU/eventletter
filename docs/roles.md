# Roles in a project

Each member of a project has one of four roles. They are set under
"Project settings", tab "Members".

| Role | May |
|---|---|
| Responsible | Everything: send and schedule, delete, settings, senders, forms, contacts, API keys, members |
| Editing | Prepare emails, events, date polls, templates, layouts and dossiers, preview them and send test emails. Look at contacts |
| Helping | Open events and date polls, see replies and participant lists, record attendance. Entering the reply or the answers of another person is for those who edit |
| Reading | See the lists of emails, events and date polls, numbers, sent emails and the archive |

A member without a chosen role is responsible. After an update nothing
changes until somebody chooses a role. This is on purpose: only a role that
takes rights away is stored, so a member who is added in another way, or whose
stored role is gone, is responsible.

## Members

- Administrators of the instance add members, with the email address of an
  account that exists. Accounts are created under "Users".
- Responsible members change roles and remove members.
- A project always keeps at least one responsible member.

## What editing does not include

What is already on its way is changed only by a responsible member: a
scheduled email, an event with sent invitations, a date poll that was started
and a layout that a scheduled email, a published event or a started date poll
uses. The same applies to a reply that could give a place to someone on the
waiting list, and to deleting files of a campaign template.

## Good to know

- Exports of lists with names follow the settings of
  [exports](exports.md) on top of the role.
- An [AI assistant](ai-assistants.md) that a member connected reads what the
  role of that member allows, and follows a change of the role at once.
- API keys work only for responsible members. A key of a member who gets
  another role stops working until the role is changed back.
- The file library of the email editor belongs to the project. Members who
  edit can upload files there and add files to event templates. Only
  responsible members delete them.
- Only responsible members change contact groups (segments). Members who edit
  see the list of groups.
- The pages for senders, forms, changing contact groups and the import of
  contacts are open to responsible members only.
- Editors check the sign-in and the role at every step, also on a page that is
  already open.
- Roles separate what people do, not what they can know. Contacts that a group
  must not see belong into a project of their own.
