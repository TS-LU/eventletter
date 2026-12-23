# 0040. Search in a project

- Status: Accepted
- Date: 2026-12-22

## Context

Events, polls and email campaigns have their own lists. Whoever remembers a
word but not the kind of thing has to look through each list. The roadmap asks
for one search across them.

## Decision

- **One project at a time.** The page belongs to a project, like every list.
- **What is searched:** titles and places of events, titles of polls, subjects
  of email campaigns. Not searched: replies and answers (named or anonymous),
  contacts, descriptions, email texts, dossiers and templates.
- **Roles** ([ADR 0028](0028-project-roles.md)): a kind is searched only if
  the role opens its list, and a result is a link only if the role opens its
  page. Nothing shows that the lists do not already show.
- **Trash:** only the live tables are read, so deleted items are not found
  ([ADR 0015](0015-trash.md)). Archived events and polls are found and marked.
- **Matching:** every word, in any order; upper and lower case and accents do
  not matter, and "ß" is found by "ss"; `%` and `_` are ordinary characters.
  PostgreSQL composes the letters and folds the accents (`normalize`,
  `translate`), so no extension and no permission of a database administrator
  is needed.
- **Limit:** 20 results per kind, then "add a word" and a link to the list.
- **Address:** the query is part of the address of the page, so it can be
  reloaded and kept as a bookmark. Web server logs may record it.

## Consequences

Each query reads all events, polls and campaigns of the project. For the sizes
of associations this is fast without a search index; an index or full-text
search can be added later without changing the page.
