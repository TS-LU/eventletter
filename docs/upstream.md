# Working with upstream Keila

Eventletter is based on [Keila](https://github.com/pentacent/keila).
The strategy is described in [ADR 0001](adr/0001-fork-keila-with-in-tree-events.md).

## Branches

| Branch | Content |
|---|---|
| `main` | Eventletter. Protected, changes only through pull requests |
| `upstream` | The Keila release Eventletter is based on, unchanged |

## Merging a new Keila release

```sh
git remote add upstream https://github.com/pentacent/keila.git   # once
git fetch upstream --tags
git switch -c chore/keila-vX.Y.Z main
git merge vX.Y.Z
```

Conflicts usually appear in:

- `README.md`, `CONTRIBUTING.md`, `CHANGELOG.md`: keep the Eventletter version;
  the upstream changelog lives in `CHANGELOG.keila.md`
- `extra/`, `.github/`: keep them deleted
- Router, menu and layout templates: keep both changes

Then:

1. Run all tests.
2. Update `NOTICE.md` (base version) and `CHANGELOG.md`.
3. Open a pull request titled `Merge Keila vX.Y.Z` and merge it with
   **Create a merge commit**, never with squash.
4. After the merge, move the `upstream` branch forward to the new tag:
   `git push origin vX.Y.Z:refs/heads/upstream`
   (a fast-forward, no force push needed).

Security releases of Keila are merged with priority.

At each merge, also check whether Keila has replaced `earmark` (no longer
maintained, open advisory EEF-CVE-2026-48591), for example with MDEx, and
whether `idna` can move to 8.0 (see the roadmap).

## Keila files we have changed

The rules are in [ADR 0008](adr/0008-keep-the-fork-easy-to-update.md). Add a line
here whenever a pull request touches another Keila file. Regenerate the file
names with:

```sh
git diff --name-status upstream main | awk '$1=="M"{print $2}'
```

| File | Why |
|---|---|
| `.github/workflows/ci.yml` | CI and release workflows for Eventletter |
| `.github/workflows/release.yml` | CI and release workflows for Eventletter |
| `.gitignore` | Eventletter paths |
| `CHANGELOG.md` | Eventletter changelog (Keila: CHANGELOG.keila.md) |
| `CONTRIBUTING.md` | Eventletter contribution rules |
| `README.md` | Eventletter readme |
| `assets/js/app.js` | Marked imports of the date row script of date polls (ADR 0011) and of the "What's new" window script |
| `assets/css/styles.scss` | Theme colours as CSS variables (ADR 0004); imports of `_eventletter_footer.scss` and `_eventletter_touch.scss` (touch targets of at least 44 px on touch screens; nothing wider than the screen) |
| `assets/package-lock.json` | Dependency changes for the build |
| `assets/package.json` | Dependency changes for the build |
| `assets/static/favicon.ico` | Eventletter name and images |
| `assets/static/images/og_image.png` | Eventletter name and images |
| `assets/static/images/og_image.svg` | Eventletter name and images |
| `assets/tailwind.config.js` | Theme colours as CSS variables (ADR 0004) |
| `config/config.exs` | Oban cron entries for reminders, series and emptying the trash (ADR 0015); filtered request parameters (codes, tokens) |
| `config/runtime.exs` | Theme, source-code-link, `TWO_FACTOR` and `TRUSTED_PROXIES` settings |
| `lib/keila/auth/emails.ex` | Eventletter name in system emails |
| `lib/keila/auth/token.ex` | Token scope `auth.two_factor` for the code step at sign-in (ADR 0013, one line) |
| `lib/keila/contacts/contacts.ex` | Copy into the trash before contacts are deleted (ADR 0015, one call in each delete function) |
| `lib/keila/mailings/delivery_worker.ex` | Attach files to messages (ADR 0003, 0005); header `X-Eventletter-Message` with the message id (one call of `Keila.Delivery.put_header/2`) |
| `lib/keila/mailings/mailings.ex` | Campaign attachments on send and copy (ADR 0005); copy into the trash before a campaign is deleted (ADR 0015, one call in each delete function) |
| `lib/keila/mailings/renderer/body_renderer/block.ex` | Layout header above block campaigns (ADR 0010, one call) |
| `lib/keila/mailings/renderer/body_renderer/markdown.ex` | Layout header above Markdown campaigns (ADR 0010, one call) |
| `lib/keila_web.ex` | Import of theme helpers |
| `lib/keila_web/controllers/campaign_controller.ex` | Campaign list: filter and labels for campaign groups (ADR 0016, one call in `index/2`) |
| `lib/keila_web/controllers/template_controller.ex` | Page titles: Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/controllers/account_controller.ex` | Changing the password needs the current password and, with two-factor sign-in, a code |
| `lib/keila_web/controllers/auth_controller.ex` | Code step before the session starts when the user has a second factor; brake for wrong passwords and reset requests (`KeilaWeb.LoginBrake`) (ADR 0013) |
| `lib/keila_web/endpoint.ex` | Eventletter endpoint settings |
| `lib/keila_web/api/plugs/api_authorization_plug.ex` | User of the API key for the event history (ADR 0012, one line) |
| `lib/keila_web/router.ex` | Routes for events, email preview, themes, attachments, archive downloads, API campaign copy, API for event types and events, two-factor sign-in, campaign and event templates, new layout form, sending a campaign to more recipients, trash, campaign groups, two-factor reset by an administrator, "What's new" plug and page |
| `lib/keila_web/live/campaign_edit_live.ex` | Attachments section and test-mail errors (ADR 0005); "Save as template" event (ADR 0010) |
| `lib/keila_web/templates/account/edit.html.heex` | Neutral email placeholder; entry for two-factor sign-in (ADR 0013); fields for the current password and a code when changing the password |
| `lib/keila_web/templates/auth/login.html.heex` | Neutral email placeholder, translatable field names, sign-up link only while registration is open |
| `lib/keila_web/templates/auth/register.html.heex` | Neutral email placeholder |
| `lib/keila_web/templates/auth/reset.html.heex` | Neutral email placeholder |
| `lib/keila_web/templates/campaign/_settings_dialog.html.heex` | "Layout" label (ADR 0010) |
| `lib/keila_web/templates/campaign/edit_live.html.heex` | Theme logo, name and colours (ADR 0004); attachments section; "Save as template" button (ADR 0010) |
| `lib/keila_web/templates/campaign/_send_dialogs.html.heex` | Placeholder warning in the send and schedule dialogs (ADR 0010) |
| `lib/keila_web/templates/campaign/index.html.heex` | Segment and number of recipients under the subject (one component call); filter by campaign group above the list and group labels per campaign (ADR 0016, two component calls, empty state only without a group filter) |
| `lib/keila_web/templates/campaign/stats_live.html.heex` | "Send to more recipients" button for sent campaigns |
| `lib/keila_web/templates/campaign/new.html.heex` | Theme logo, name and colours (ADR 0004); attachments section; link to campaign templates; "Layout" labels (ADR 0010); editor choices stack on narrow screens |
| `lib/keila_web/templates/contact/_list.html.heex` | The contact form scrolls on its own on narrow screens (`overflow-x-auto` on the form, marked) |
| `lib/keila_web/templates/email_dialog/_settings.html.heex` | "Layout" label (ADR 0010) |
| `lib/keila_web/templates/error/_page.html.heex` | Theme logo, name and colours (ADR 0004); "based on Keila" for the default brand |
| `lib/keila_web/templates/layout/_footer.html.heex` | Theme logo, name and colours (ADR 0004); "based on Keila" for the default brand; headings in the body font and underlined links (`_eventletter_footer.scss`) |
| `lib/keila_web/templates/layout/_menu.html.heex` | Theme logo, name and colours (ADR 0004); "based on Keila" for the default brand; the project block is one call of `_eventletter_project_menu.html.heex` (four groups); admin entries above account and sign out, "Shared Senders" instead of a second "Senders"; campaign statistics of all projects for administrators (ADR 0016); "What's new" entry below "Account". On an upstream merge, move new Keila project entries into the Eventletter file |
| `lib/keila_web/templates/layout/root.html.heex` | Theme logo, name and colours (ADR 0004); attachments section; "What's new" window (one component call) |
| `lib/keila_web/templates/project/delete.html.heex` | Note that nothing of a deleted project goes to the trash (ADR 0015) |
| `lib/keila_web/templates/project/show.html.heex` | Cards replaced by one call of `_eventletter_overview.html.heex` (four groups); setup hints only while a sender or contacts are missing. On an upstream merge, keep the call and move new Keila cards into the Eventletter file |
| `lib/keila_web/controllers/project_controller.ex` | Numbers of upcoming events and open date polls for the overview |
| `lib/keila_web/views/layout_view.ex` | `show_project_submenu?/2` removed; the project menu shows all entries on every page |
| `lib/keila_web/live/sender_edit_live.ex` | "Check connection" submits the form to `Keila.Mailings.ConnectionCheck` without saving |
| `lib/keila_web/templates/sender/_smtp_config.html.heex` | Button "Check connection" (`KeilaWeb.ConnectionCheck`) |
| `lib/keila_web/templates/sender/edit_live.html.heex` | Result of the connection check |
| `lib/keila_web/templates/public_form_layout/root.html.heex` | Theme logo, name and colours (ADR 0004); brand line without a theme |
| `lib/keila_web/templates/template/_edit_hybrid.html.heex` | Header and logo fields of classic layouts (ADR 0010, one component call) |
| `lib/keila_web/templates/template/_empty_state.html.heex` | Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/templates/template/clone.html.heex` | Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/templates/template/edit_live.html.heex` | Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/templates/template/index.html.heex` | Layouts instead of templates in the interface (ADR 0010); links to the new layout form; the buttons wrap on narrow screens |
| `lib/keila_web/templates/template/new.html.heex` | Theme logo, name and colours (ADR 0004); attachments section; Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/templates/user_admin/index.html.heex` | Button per user to reset the second factor (ADR 0013, one link next to "Login as"); the table scrolls on its own on narrow screens |
| `lib/keila_web/views/campaign_view.ex` | Helpers for attachments and test-mail errors |
| `mix.exs` | Name, version and dependencies (TOTP and QR code for ADR 0013) |
| `mix.lock` | Dependency changes |
| `priv/gettext/de/LC_MESSAGES/default.po` | Strings used by our hooks in Keila templates; translated texts of Keila error pages |
| `priv/gettext/default.pot` | Strings used by our hooks in Keila templates; translated texts of Keila error pages |
| `priv/gettext/fr/LC_MESSAGES/default.po` | Strings used by our hooks in Keila templates; translated texts of Keila error pages |
| `priv/vendor/keila-icons/logo.svg` | Eventletter mark (default logo) |
| `test/keila/auth/system_mailer_worker_test.exs` | Tests adapted for hooks |
| `test/keila_web/controllers/account_controller_test.exs` | Password change with the current password |
| `test/keila_web/controllers/template_controller_test.exs` | Tests adapted for hooks ("layout" headings, ADR 0010) |
| `test/support/test_sender_adapter.ex` | Tests adapted for hooks |

## Monthly check

The workflow `upstream-check.yml` opens an issue "Upstream Keila vX.Y.Z available"
when Keila has released a version newer than the base version in `NOTICE.md`.

