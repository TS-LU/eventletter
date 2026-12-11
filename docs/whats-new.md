# What's new window

After an update, users see a short window with the most important changes
the first time they open a page. The same notes are on the page
**What's new** in the menu, for all versions.

## How it works

- The notes are Markdown files in `priv/whats_new/<version>.<language>.md`,
  for example `0.3.8.de.md`. English is required, German and French are
  written for every release. Luxembourgish is optional; without it the
  German notes are shown, other languages fall back to English.
- Each file has three to six points in everyday language. The only link is
  "All changes" to the release in the public repository, added by the
  window itself.
- The window opens once per user and version, on the first page that is
  delivered after the update. A redirect does not count. Escape and the
  close button close it.
- Users who have seen no version yet, such as new users or all users of a
  new installation, get no window. Only the current version is remembered
  for them.
- The table `user_seen_versions` keeps which version each user has seen.
  Deleting a user deletes the rows.
- A version without notes shows no window.

## Writing the notes for a release

The release pull request adds the three files for the new version (see
`tools/publish/README.md`). A test checks that every version has English
notes, three to six points and no links to other sites.
