# Working with upstream Keila

EventLetter is based on [Keila](https://github.com/pentacent/keila).
The strategy is described in [ADR 0001](adr/0001-fork-keila-with-in-tree-events.md).

## Branches

| Branch | Content |
|---|---|
| `main` | EventLetter. Protected, changes only through pull requests |
| `upstream` | The Keila release EventLetter is based on, unchanged |

## Merging a new Keila release

```sh
git remote add upstream https://github.com/pentacent/keila.git   # once
git fetch upstream --tags
git switch -c chore/keila-vX.Y.Z main
git merge vX.Y.Z
```

Conflicts usually appear in:

- `README.md`, `CONTRIBUTING.md`, `CHANGELOG.md`: keep the EventLetter version;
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

Security releases of Keila are merged with priority. Every Keila release gets an
entry in [upstream-log.md](upstream-log.md), also when it is skipped.

EventLetter renders Markdown with MDEx through `Keila.Markdown`
([ADR 0027](adr/0027-markdown-renderer.md)). When a merge adds a call to
`Earmark`, point it to that module. At each merge, also check whether `idna`
can move to 8.0 (see the roadmap).

## Zones

[ADR 0018](adr/0018-soft-fork-with-zones.md) divides the code into three zones.

| Zone | What | Rule |
|---|---|---|
| Green | Everything of EventLetter: own modules, tables, templates, pages, theme, translations, tests, documentation | Free |
| Yellow | Keila's interface: templates, views, components, LiveViews and controllers of the screens, `router.ex`, `assets/`, Keila's translations and tests | Changes allowed, also larger ones; list the file below with the reason; solve conflicts at the next merge. Replaced screens are removed in a pull request of their own |
| Red | Keila's core, see the paths below | Only when needed, small, with a test, marked in the list below. Take over Keila's security fixes. Offer general improvements to Keila |

Red paths (Keila files; EventLetter's own files in the same folders are green):

- `lib/keila/mailings/` except our own modules: delivery, sender adapters, renderers, campaign and message schemas
- `lib/keila/templates/` (email templates, HTML cleaning, Liquid)
- `lib/keila/contacts/` (contacts, forms, imports) and `lib/keila/tracking/`
- `lib/keila/auth/`, `lib/keila/accounts/` and `lib/keila_web/helpers/auth_session/` (sign-in, sessions, tokens, permissions)
- `lib/keila/files/`, `lib/keila/mailer.ex`, `lib/keila/hasher.ex`, `lib/keila/email_address.ex`, `lib/keila/email_header.ex`
- `lib/keila_web/api/` (API controllers, schemas, plugs)
- `lib/keila_web/controllers/auth_controller.ex`, `account_controller.ex`, `api_key_controller.ex` (sign-in, account, API keys)
- `lib/keila_web/controllers/public_form_controller.ex`, `public_campaign_controller.ex`, `tracking_controller.ex`, `ses_webhook_controller.ex`, `local_file_controller.ex`
- `lib/keila_web/endpoint.ex`, `config/runtime.exs` for security settings, `mix.exs` and `mix.lock` (dependencies follow the maintenance day)

Keila files in the red zone that EventLetter already changes (each a small
hook, see the list below): `lib/keila/auth/token.ex`,
`lib/keila/contacts/contacts.ex`, `lib/keila/repo/id.ex`, `lib/keila/mailer.ex`, `lib/keila/mailings/campaign_renderer.ex`, `lib/keila/mailings/delivery_worker.ex`,
`lib/keila/mailings/mailings.ex`, `lib/keila/mailings/transactional_message.ex`, the two body renderers
`lib/keila/mailings/renderer/body_renderer/block.ex` and `markdown.ex`,
`lib/keila_web/api/plugs/api_authorization_plug.ex`,
`lib/keila_web/controllers/public_campaign_controller.ex`,
`lib/keila_web/endpoint.ex`, `lib/keila_web/controllers/auth_controller.ex` and `account_controller.ex`,
and the session helpers `auth_session.ex`, `auth_session_plug.ex` and `require_auth_plug.ex`.
Public addresses with a random key (`Keila.PublicAddress`) add a hook to
`lib/keila/mailings/campaign_renderer.ex`, `mailings.ex`, the form and campaign
schemas, `public_form_controller.ex` and the form view of the API.

## Keila files we have changed

The rules are in [ADR 0008](adr/0008-keep-the-fork-easy-to-update.md) and, for the
zones, [ADR 0018](adr/0018-soft-fork-with-zones.md). Add a line
here whenever a pull request touches another Keila file. Regenerate the file
names with:

```sh
git diff --name-status upstream main | awk '$1=="M"{print $2}'
```

| File | Why |
|---|---|
| `config/config.exs`, `config/runtime.exs`, `lib/keila/application.ex`, `lib/keila/auth/token.ex`, `lib/keila/release_tasks.ex`, `lib/keila_web/router.ex` | Keys of the whole instance (`Keila.InstanceKeys`, ADR 0036), health, state and numbers (`Keila.Operations`); a minimum length for `SECRET_KEY_BASE`, also `ops/Dockerfile` for the revision, `ops/entrypoint.sh` (Eventletter) and the unprivileged user |
| `lib/keila/mailings/delivery_worker.ex`, `lib/keila/mailings/scheduler.ex`, `lib/keila/mailings/deliver_scheduled_campaigns_worker.ex` | **Red zone.** Held sending (ADR 0036): one check in each of the three, the rest is in `Keila.Operations.Sending` |
| `lib/keila_web/endpoint.ex`, `lib/keila_web/api/`, `lib/keila_web/live/campaign_edit_live.ex`, `lib/keila_web/controllers/campaign_controller.ex`, `lib/keila_web/templates/` (layout, campaign) | Held sending (ADR 0036): 503 for requests that would send, band, note for newsletters that were due |
| `lib/keila_web/endpoint.ex`, `lib/keila/application.ex`, `lib/keila_web/router.ex` | Maintenance mode (ADR 0036): one plug, queues that start paused |
| `lib/keila_web/controllers/tracking_controller.ex`, `lib/keila/mailings/deliver_scheduled_campaigns_worker.ex`, `lib/keila/mailings/campaign_render_rescue_worker.ex` | Maintenance mode (ADR 0036): no click counted meanwhile, the jobs of every minute do not pile up |
| `.github/workflows/ci.yml` | CI and release workflows for EventLetter |
| `.github/workflows/release.yml` | CI and release workflows for EventLetter |
| `.gitignore` | EventLetter paths |
| `CHANGELOG.md` | EventLetter changelog (Keila: CHANGELOG.keila.md) |
| `CONTRIBUTING.md` | EventLetter contribution rules |
| `README.md` | EventLetter readme |
| `assets/js/app.js` | Marked imports of the date row script of date polls (ADR 0011), of the "What's new" window script, of the side menu script (`hooks/eventletter-menu.js`), of light and dark (`hooks/eventletter-theme.js`), of inserting at the cursor (`editor/insert-at-cursor.js`) and of the hook of the visual editor (`hooks/visual-editor.js`, ADR 0017) and of the choice limit of polls (`hooks/poll-choices.js`, ADR 0029) and of the text to read to the end (`hooks/notice-gate.js`, ADR 0033) |
| `assets/css/_header.scss` | Focus ring on the button of the hidden menu switch |
| `assets/js/hooks/date-time.js` | Short form of the local date and time, with an optional time zone, for the cards of the project list; dates in the language of the page |
| `assets/css/styles.scss` | Theme colours as CSS variables (ADR 0004); imports of `_eventletter_footer.scss`, `_eventletter_touch.scss` (touch targets of at least 44 px on touch screens; nothing wider than the screen) and `_eventletter_menu.scss` (side menu in groups; page columns follow the width of the bar; page footer hidden for signed-in users); import of `_eventletter_visual_editor.scss` (ADR 0017); buttons filled with the accent colour or with a neutral border, at least 44 px high, wider page margins, import of `_eventletter_tokens.scss` |
| `assets/package-lock.json` | Dependency changes for the build |
| `assets/js/campaign-editors/mjml/index.js` | Code editor as insert target; takes over the source after the visual editor changed it (ADR 0017) |
| `assets/js/app.js`, `assets/js/campaign-editors/block/index.js`, `markdown/index.js`, `mjml/index.js`, `assets/css/styles.scss` | Every editor is a target for inserting an event or a poll (`editor/insert-block.js`, `editor/block-dialogs.js`); import of `_eventletter_insert_block.scss` |
| `lib/keila_web/live/campaign_edit_live.ex`, `lib/keila_web/templates/campaign/edit_live.html.heex`, `_send_dialogs.html.heex` | Buttons, dialogs and notes for events and polls in a newsletter (`KeilaWeb.CampaignBlocks`, one call on mount) |
| `lib/keila/mailings/mailings.ex` | **Red zone.** Copying a campaign also copies which events and polls it contains (`Keila.Events.CampaignBlocks.copy/2`, `Keila.Polls.CampaignBlocks.copy/2`, one line each) |
| `assets/js/campaign-editors/block/blocks/social-icons/index.js` | The colour options are built as elements instead of HTML |
| `assets/js/campaign-editors/markdown/markdown-serializer.js` | Backslashes in the address and title of an image are escaped |
| `lib/keila_web/components/email_editor_live.ex` | Assign `visual_editor` (ADR 0017) |
| `lib/keila_web/templates/email_editor/email_editor.html.heex` | Visual campaigns render `_visual_editor.html` (ADR 0017) |
| `assets/package.json` | Dependency changes for the build; grapesjs and grapesjs-mjml for the visual editor, TipTap for its fill-in mode (ADR 0017) |
| `assets/static/favicon.ico` | EventLetter name and images |
| `assets/static/images/og_image.png` | EventLetter name and images |
| `assets/static/images/og_image.svg` | EventLetter name and images |
| `assets/js/hooks/campaign-stats-chart.js` | Colours of legend, grid and axis follow light or dark |
| `assets/tailwind.config.js` | Theme colours as CSS variables (ADR 0004); the grey scale comes from custom properties too (`_eventletter_tokens.scss`), and so does the colour of `text-white` |
| `lib/keila/mailings/campaign_renderer.ex` | **Red zone.** Placeholders such as `%Vorname%` become Liquid before a campaign is rendered (`Keila.SimplePlaceholders`, one call at the end of `to_input/3`) |
| `lib/keila/mailings/renderer.ex` | **Red zone.** Liquid in `campaign.subject` is rendered before a layout shows it (`render_campaign_subject/1`, one call at the end of `build_assigns/1`) |
| `assets/js/app.js`, `assets/js/campaign-editors/markdown/index.js`, `assets/js/campaign-editors/block/index.js`, `lib/keila_web/templates/email_editor/_markdown_editor.html.heex`, `_text_editor.html.heex`, `lib/keila_web/templates/campaign/edit_live.html.heex` | Buttons that insert placeholders (`KeilaWeb.PlaceholderButtons`, `editor/placeholder-buttons.js`); every editor is an insert target |
| `config/config.exs` | Oban cron entries for reminders, series and emptying the trash (ADR 0015); filtered request parameters (codes, tokens); esbuild entries `js/visual-editor.js` and `js/fill-in.js` (ADR 0017) and `js/passkey.js` (ADR 0014), `js/copy-link.js` (personal link of an open poll); counters of requests are kept for less than a day |
| `lib/keila/mailings/mailings.ex`, `lib/keila_web/live/campaign_edit_live.ex` | An email to all contacts leaves out contacts that only registered for an event (`Registrations.audience_filter/1`, ADR 0031, one line each) |
| `config/config.exs` | Oban cron entry that removes expired registrations (ADR 0031, one line) and one that erases registrations after the retention period (ADR 0032, one line) |
| `lib/keila_web/controllers/project_controller.ex`, `lib/keila_web/templates/project/new.html.heex` | The question about the purpose of the organisation when a project is created, saved with `Keila.Privacy.save/3` (ADR 0032) |
| `lib/keila_web/views/helpers/theme_helpers.ex` | The source link of the public pages points to the tag of the running version (`Keila.Instance.source_code_url/0`, ADR 0032, one line) |
| `config/runtime.exs` | Theme, source-code-link, `TWO_FACTOR`, `TRUSTED_PROXIES`, `TERMS_FILE`, `MANAGED_SERVICE`, `SESSION_DAYS` and `SESSION_MAX_DAYS` settings; update check with `DISABLE_UPDATE_CHECK` |
| `lib/keila_web/helpers/captcha/captcha.ex`, `lib/keila_web/views/public_form_view.ex`, `lib/keila_web/controllers/public_form_controller.ex` | Without both captcha keys no widget is shown, nothing is checked and no captcha is noted, marked |
| `config/config.exs`, `config/runtime.exs` | The test keys of hCaptcha are no longer the default; they are set for tests only |
| `lib/keila/instance.ex` | The update check reads the releases of EventLetter instead of those of Keila |
| `lib/keila/instance/schemas/release.ex` | A release needs no changelog text |
| `lib/keila/auth/emails.ex` | EventLetter name in system emails |
| `lib/keila/auth/token.ex` | Token scopes `auth.two_factor` for the code step at sign-in (ADR 0013) and `auth.passkey_challenge` for a passkey challenge (ADR 0014) |
| `lib/keila_web/router.ex` | Three public routes to sign in with a passkey alone and to remove passkeys after a password reset (`KeilaWeb.PasskeySignInController`, ADR 0039) |
| `lib/keila_web/router.ex`, `config/config.exs` | Two public routes for the questions of an event (notice and deleting health information); answers, guest names, consents and questions are filtered from the log (ADR 0044) |
| `lib/keila_web/controllers/auth_controller.ex`, `lib/keila_web/templates/auth/reset_change_password_success.html.heex` | After a password reset, the passkeys that still sign in without the password, each with a button to remove it (ADR 0039) |
| `lib/keila/contacts/contacts.ex` | Copy into the trash before contacts are deleted (ADR 0015, one call in each delete function) |
| `lib/keila/templates/default_template.ex`, `hybrid_template.ex`, `priv/email_templates/` | No "Powered by Keila" line in the signatures; the starting texts show neutral examples with pictures of this repository |
| `priv/gettext/en/` | English texts say EventLetter where Keila names itself |
| `lib/keila_web/api/`, `lib/keila/contacts/query.ex`, placeholders in `lib/keila_web/templates/` and `priv/gettext/` | Name EventLetter instead of Keila and use example.org as the example address |
| `lib/keila/mailings/renderer/liquid_renderer.ex`, `lib/keila/mailings/renderer/body_renderer/block.ex`, `lib/keila_web/gettext/markdown_helpers.ex` | Markdown is rendered by `Keila.Markdown` (MDEx) instead of Earmark (ADR 0027) |
| `lib/keila_web/router.ex` | Plug for the roles of a project on all routes inside a project (ADR 0028) |
| `lib/keila_web/api/plugs/api_authorization_plug.ex`, `lib/keila_web/controllers/campaign_controller.ex`, `lib/keila_web/live/campaign_edit_live.ex`, `lib/keila_web/templates/campaign/edit_live.html.heex` | Roles of a project: API keys of responsible members only, no sending without the right (ADR 0028) |
| `lib/keila/mailer.ex` | Newer Swoosh versions (1.31 for idna 8) return the parse error of an invalid address instead of raising it; it is mapped to `:invalid_email` as before; in the demo instance `deliver/2` drops the email (ADR 0021, one function); with the Mailpit add-on it sends everything to Mailpit |
| `lib/keila/mailings/campaign_renderer.ex` | MJML of a visual campaign goes through `KeilaWeb.VisualEditor.prepare_for_render/1` (unsubscribe footer, font without download; ADR 0017, one call) |
| `lib/keila_web/helpers/auth_session/put_locale_plug.ex` | A regional code in the header `accept-language` (`de-DE`) also tries its base language (`de`); `session: false` for pages without the session (open polls); `put_locale/1` is public for the code step of two-factor sign-in |
| `lib/keila/mailings/delivery_worker.ex` | Attach files to messages (ADR 0003, 0005); header `X-Eventletter-Message` with the message id (one call of `Keila.Delivery.put_header/2`) |
| `lib/keila/mailings/schemas/sender_config.ex`, `lib/keila/mailings/scheduler.ex`, `lib/keila/mailings/sender_adapters/ses.ex`, `lib/keila/mailings/sender_adapters/shared_ses.ex`, `lib/keila/contacts/contacts.ex`, `lib/keila/files/files.ex`, `lib/keila/contacts/schemas/form_settings.ex`, `lib/keila_web/controllers/public_form_controller.ex`, `lib/keila_web/views/public_form_layout_view.ex`, `lib/keila/mailings/double_opt_in_message.ex`, `lib/keila_web/helpers/contacts_csv_export.ex`, `lib/keila_web/live/contact_import_live.ex`, `lib/keila_web/controllers/campaign_controller.ex`, `lib/keila_web/templates/campaign/share.html.heex`, `lib/keila_web/templates/sender/_smtp_config.html.heex`, `lib/keila_web/templates/sender/edit_live.html.heex`, `assets/js/hooks/date-time.js` | Fixes of single defects: rate limits above zero, signature version 2 and HTTPS for SES notices, the access key of a shared SES sender for confirming sender addresses, passwords and keys of senders hidden in logs, status `unsubscribed`, `get_project_file/2`, checked colors and addresses of forms, plain values in the double opt-in email, no-store and no time limit for the contact export, import file removed in all cases, copy button without submit, quoted values in `x-data`, dates without a time zone shift |
| `lib/keila/mailings/mailings.ex` | `prune_messages/1` looks for bodies and attachments in two queries, so that the partial index is used |
| `lib/keila/mailings/mailings.ex` | Campaign attachments on send and copy (ADR 0005); copy into the trash before a campaign is deleted (ADR 0015, one call in each delete function) |
| `lib/keila/mailings/renderer/body_renderer/block.ex` | Layout header above block campaigns (ADR 0010, one call) |
| `lib/keila/mailings/renderer/body_renderer/markdown.ex` | Layout header above Markdown campaigns (ADR 0010, one call) |
| `lib/keila_web/templates/instance_admin/show.html.heex` | Newer versions as links to their release pages; without the update check a link to the EventLetter releases |
| `priv/gettext/*/LC_MESSAGES/{default,admin,auth}.po` | The translations say "EventLetter" where the source text says "Keila"; the source texts stay |
| `lib/keila_web.ex` | Import of theme helpers; `start_auth_session/3` with the option `remember`; every LiveView checks the live connection (`KeilaWeb.LiveAuth`, ADR 0028) |
| `lib/keila/admin.ex`, `lib/keila_web/controllers/user_admin_controller.ex` | Deleting users runs in one transaction and stops with `{:error, :shared_project}` when a project of the account is shared with another account (red zone, small, with a test) |
| `lib/keila/admin.ex` | Files of projects removed with a user are deleted |
| `lib/keila_web/templates/shared_sender_admin/index.html.heex` | The create button fits the width of a phone |
| `lib/keila/mailings/delivery_worker.ex` | Right before the email is handed to the mail server, a running deletion of the contact is awaited and the message checked once more |
| `lib/keila_web/controllers/` (every `live_render`), `project_settings_controller.ex`, `lib/keila_web/helpers/auth_session/auth_session.ex` | Hands the sign-in check to the LiveView and rechecks open pages after signing out or a change of members (ADR 0028) |
| `lib/keila_web/controllers/campaign_controller.ex` | Campaign list: filter and labels for campaign groups (ADR 0016, one call in `index/2`); new visual campaigns (ADR 0017); the first campaign starts with the sender and layout set for the project (ADR 0019, one marked line in `new_campaign_changeset/1`); passes on that the editor was opened from the assistant (ADR 0022) |
| `lib/keila_web/controllers/template_controller.ex` | Page titles: Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/controllers/account_controller.ex` | Changing the password needs the current password and, with two-factor sign-in, a code; the new session keeps the choice to stay signed in |
| `lib/keila_web/controllers/auth_controller.ex` | Code step before the session starts when the user has a second factor; the reset link is used up in the transaction that changes the password; brake for wrong passwords and reset requests (`KeilaWeb.LoginBrake`) (ADR 0013); choice "Stay signed in on this device"; notice "session expired" on the sign-in page after an expired form; terms of use of the operator at the registration (ADR 0033); the demo login is filled in and not kept by default |
| `lib/keila_web/endpoint.ex` | EventLetter endpoint settings; session cookie kept for 30 days (`max_age`); personal links and the pages of open polls (`/o`) stay out of the request log; size limits for requests (uploads 12 MB, form fields of uploads 1 MB, JSON 8 MB) |
| `lib/keila_web/endpoint.ex`, `config/runtime.exs`, `assets/js/app.js`, `lib/keila_web/templates/layout/app.html.heex` | Further addresses for the live connection with `URL_ADDITIONAL_ORIGINS` and a message when an address is refused (`KeilaWeb.AllowedOrigins`, `LiveOriginPlug`, `LiveOriginNotice`, `hooks/live-origin.js`) |
| `lib/keila_web/helpers/auth_session/auth_session.ex` | The session token gets its lifetime from `KeilaWeb.AuthSession.Lifetime` |
| `lib/keila_web/helpers/auth_session/auth_session_plug.ex` | Extends the session token while it is used; marks an expired session |
| `lib/keila_web/helpers/auth_session/require_auth_plug.ex` | Notice "You were signed out" after an expired session; administrators go to the notes before the start until they are acknowledged (ADR 0033, one call) |
| `lib/keila/tracking/tracking.ex`, `lib/keila_web/controllers/tracking_controller.ex`, `lib/keila_web/router.ex`, `lib/keila/mailings/campaign_renderer.ex`, `lib/keila_web/templates/campaign/stats_live.html.heex` | Counting links without knowing who, and their numbers in the statistics (`Keila.Tracking.Counting`) |
| `lib/keila/mailings/delivery_worker.ex`, `lib/keila/mailings/scheduler.ex`, `lib/keila/mailings/schemas/message.ex`, `lib/keila_web/live/campaign_stats_live.ex`, `lib/keila_web/templates/campaign/stats_live.html.heex` | Another try after a 4xx reply of the mail server (`Keila.Mailings.DeliveryRetry`); a candidate to offer upstream |
| `lib/keila/tracking/tracking.ex`, `lib/keila_web/controllers/tracking_controller.ex`, `lib/keila/mailings/mailings.ex`, `lib/keila/campaign_stats.ex`, `config/config.exs` | Old links record nothing; old opens and clicks become sums (`Keila.Tracking.Retention`) |
| `lib/keila/application.ex`, `config/runtime.exs` | `CRON_OFFSET_MINUTES` shifts the cron jobs (`Keila.CronOffset`) |
| `lib/keila/auth/auth.ex`, `lib/keila_web/controllers/api_key_controller.ex`, `lib/keila_web/templates/api_key/`, `lib/keila_web/views/api_key_view.ex`, `lib/keila_web/api/errors.ex` | Rights and an end for new API keys (ADR 0034) |
| `lib/keila_web/api/plugs/api_authorization_plug.ex` | User of the API key for the event history (ADR 0012, one line); checks the rights of the key (ADR 0034) |
| `lib/keila_web/router.ex` | Routes for events, email preview, themes, attachments, archive downloads, API campaign copy, API for event types and events, two-factor sign-in, campaign and event templates, new layout form, search in a project (ADR 0040), sending a campaign to more recipients, trash, campaign groups, two-factor reset by an administrator, "What's new" plug and page, settings of a project in tabs (ADR 0019), page "Backups" and export of a project as ZIP (ADR 0020), page "Important notes before the start" (ADR 0033), assistants for a new email and a new event (ADR 0022), `KeilaWeb.DemoPlug` in the browser pipeline (ADR 0021); `KeilaWeb.LoginCsrfPlug` instead of `protect_from_forgery` in the browser pipeline |
| `lib/keila_web/live/campaign_edit_live.ex` | Attachments section and test-mail errors (ADR 0005); "Save as template" event (ADR 0010); upload size limit in the demo instance (ADR 0021, one line); link back to the assistant (ADR 0022) |
| `lib/keila_web/live/content_template_edit_live.ex` | Upload size limit in the demo instance (ADR 0021, one line) |
| `lib/keila_web/components/file_manager_live.ex` | Upload size limit in the demo instance (ADR 0021, one line); its events check the browser session and the role themselves, because events of a component do not pass the page hooks (ADR 0028) |
| `lib/keila_web/templates/email_editor/_wysiwyg_dialogs.html.heex` | Hands the sign-in of the page to the file library (ADR 0028, one line) |
| `lib/keila/contacts/form_action_handler.ex`, `lib/keila/contacts/schemas/segment.ex`, `lib/keila_web/controllers/public_form_controller.ex`, `lib/keila_web/api/schema.ex`, `api/schemas/`, `api/validators/api_contact_filter_validator.ex`, `api/controllers/api_form_controller.ex` | Error pages of forms show only what was sent; a confirmation link needs its signature and works once; the API refuses requests without `data` and filters that cannot be applied; no form submissions while sending is held |
| `lib/keila/repo/id.ex`, `config/config.exs`, `lib/keila_web/controllers/ses_webhook_controller.ex`, `lib/keila/contacts/contacts.ex` | No old-form IDs for EventLetter types; mail provider keys and addresses stay out of the logs; a longer time limit for deleting many contacts |
| `lib/keila/auth/auth.ex`, `lib/keila_web/controllers/auth_controller.ex`, `api_key_controller.ex`, `user_admin_controller.ex`, `lib/keila_web/templates/api_key/new.html.heex`, `templates/user_admin/`, `lib/keila_web/router.ex`, `lib/keila_web/live/campaign_edit_live.ex` | The password again before creating an API key and before signing in as another user; open pages stop after a password reset or a deleted account; a second factor that is turned off or replaced ends the other sessions; nobody deletes their own account in the user management; preview emails are limited per hour (ADR 0013) |
| `lib/keila/auth/auth.ex` | `reset_password/2`: one password change for one reset link |
| `lib/keila_web/templates/account/edit.html.heex` | Neutral email placeholder; entry for two-factor sign-in (ADR 0013); fields for the current password and a code when changing the password; the switch between light and dark |
| `lib/keila_web/templates/auth/login.html.heex` | Neutral email placeholder, translatable field names, sign-up link only while registration is open; box "Stay signed in on this device", in the accent colour; the demo fills in its login; button to sign in with a passkey (one component call, ADR 0039) |
| `lib/keila_web/templates/auth/register.html.heex` | Neutral email placeholder; the terms of use of the operator with the scroll area and the box, if there is a file (ADR 0033) |
| `lib/keila_web/templates/auth/reset.html.heex` | Neutral email placeholder; sign-up link only while registration is open |
| `lib/keila_web/templates/campaign/_settings_dialog.html.heex` | "Layout" label (ADR 0010); note about click counting |
| `lib/keila_web/templates/campaign/edit_live.html.heex` | Theme logo, name and colours (ADR 0004); attachments section; "Save as template" button (ADR 0010); visual editor mode and insert target on the subject (ADR 0017); link back to the assistant (ADR 0022) |
| `lib/keila_web/templates/campaign/_send_dialogs.html.heex` | Placeholder warning in the send and schedule dialogs (ADR 0010) |
| `lib/keila_web/templates/campaign/index.html.heex` | Segment and number of recipients under the subject (one component call); filter by campaign group above the list and the dossiers of each campaign as links (ADR 0016, two component calls, empty state only without a group filter); filled button for a new campaign, card title style |
| `lib/keila_web/templates/campaign/stats_live.html.heex` | "Send to more recipients" button for sent campaigns; buttons to download the numbers as CSV and XLSX |
| `lib/keila_web/templates/campaign/new.html.heex` | Theme logo, name and colours (ADR 0004); attachments section; link to campaign templates; "Layout" labels (ADR 0010); editor choices stack on narrow screens; choice "Visual" (ADR 0017); link to the assistant (ADR 0022) |
| `lib/keila_web/templates/campaign/delete.html.heex`, `contact/delete.html.heex` | The dialog says that a copy stays in the trash |
| `lib/keila_web/templates/contact/`, `segment/`, `campaign/edit_live.html.heex` | Actions that the role does not allow are not offered |
| `lib/keila_web/templates/contact/_tabs.html.heex` | White text on the active tab for enough contrast (marked) |
| `lib/keila_web/templates/contact/_list.html.heex` | The contact form scrolls on its own on narrow screens (`overflow-x-auto` on the form, marked); names for the edit and delete buttons (marked) |
| `lib/keila_web/templates/email_dialog/_settings.html.heex` | "Layout" label (ADR 0010) |
| `lib/keila_web/templates/error/_page.html.heex` | Theme logo, name and colours (ADR 0004) |
| `lib/keila_web/templates/layout/_footer.html.heex` | Theme logo, name and colours (ADR 0004); one small row with the name and three links (`_eventletter_footer.scss`) |
| `lib/keila_web/templates/layout/_menu.html.heex` | Theme logo, name and colours (ADR 0004); the content of the `<nav>` is one call of `_eventletter_menu.html.heex` (class `evm`, label "Main menu"; class `evm-brand` on the logo block). The entries come from `KeilaWeb.EventletterMenu`: four project groups and "Account and info" with administration, account, "What's new", sign out and the footer links. On an upstream merge, move new Keila menu entries into `KeilaWeb.EventletterMenu`; the switch of the menu on phones can be reached with the keyboard |
| `lib/keila_web/templates/layout/app.html.heex` | Banner of the demo instance (ADR 0021, one component call) |
| `lib/keila_web/templates/layout/root.html.heex` | Theme logo, name and colours (ADR 0004); attachments section; "What's new" window (one component call); the chip with the project above the page on tablets; the script that sets light or dark before the first paint |
| `lib/keila_web/templates/project/delete.html.heex` | Note that nothing of a deleted project goes to the trash (ADR 0015) |
| `lib/keila_web/templates/project/show.html.heex` | Heading with the button "New" in place of "Settings"; cards replaced by one call of `_eventletter_home.html.heex` (start page) and one of `_eventletter_overview.html.heex` (four groups); setup hints only while a sender or contacts are missing. On an upstream merge, keep the call and move new Keila cards into the EventLetter file |
| `lib/keila_web/controllers/project_controller.ex` | Numbers of upcoming events and open date polls for the overview; next event and activity of the start page (`Keila.ProjectHome`); figures for the cards of the project list |
| `lib/keila_web/views/project_view.ex` | Tasks and activity texts of the start page |
| `lib/keila_web/templates/project/index.html.heex` | The list of projects shows the cards of `KeilaWeb.ProjectCards`, the last one creates a project (not in the demo, nor does the welcome box offer it). On an upstream merge, keep the calls |
| `lib/keila_web/views/layout_view.ex` | `show_project_submenu?/2` removed; the project menu shows all entries on every page |
| `lib/keila/mailings/delivery_worker.ex`, `message_actions/`, `lib/keila/contacts/contacts.ex` | The contact is checked again when a campaign email is sent; a bounce never replaces an unsubscribe; unsubscribes and complaints are stored in one transaction, marked |
| `test/keila/mailings/delivery_worker_test.exs` | Campaign messages carry the address of their contact, marked |
| `lib/keila/mailings/delivery_worker.ex` | The warning for a failed email names the message and the kind of the error, not the address |
| `lib/keila/mailings/renderer.ex`, `priv/email_templates/default-text-template.txt` | The text layout uses `unsubscribe_link`; `unsubscribe_url` stays as an alias for copies of the former layout |
| `lib/keila_web/live/campaign_stats_live.ex` | Link targets filled in per recipient are counted together (`Keila.Tracking.PublicLinks`) |
| `lib/keila/pagination.ex`, `lib/keila_web/controllers/contact_controller.ex` | A known total is not counted again |
| `lib/keila_web/controllers/project_controller.ex` | Numbers of the start page are counted in the database |
| `lib/keila_web/live/segment_edit_live.ex` | The campaign choices hold id and subject only |
| `config/prod.exs`, `priv/repo/seeds.exs`, `lib/keila_web/endpoint.ex`, `controllers/project_controller.ex`, `lib/keila/auth/auth.ex`, `.dockerignore` | The first password must be set; the session cookie is secure behind HTTPS; project and purpose are saved together; local .env files stay out of the image |
| `lib/keila/contacts/contacts.ex`, `mailings/mailings.ex`, `mailings/message_pruner.ex`, `projects.ex`, `lib/keila_web/controllers/local_file_controller.ex`, `public_form_controller.ex`, `config/runtime.exs` | Deleting removes the personal data that hangs on the deleted thing; expired sign-ups and files of deleted projects are removed; a negative retention period is refused; a new project starts with a period for the answers of its polls |
| `lib/keila_web/controllers/public_form_controller.ex`, `templates/public_form/confirm.html.heex` | Confirming or withdrawing a sign-up needs a click on the page; opening the link changes nothing |
| `lib/keila/contacts/form_action_handler.ex`, `lib/keila_web/controllers/public_form_controller.ex` | Without double opt-in, a public form only fills empty fields of an existing contact, does not reactivate one that unsubscribed and returns only the submitted values |
| `lib/keila_web/controllers/ses_webhook_controller.ex`, `config/runtime.exs` | Optional list of accepted SNS topics (`SES_SNS_TOPIC_ARNS`) |
| `lib/keila/mailings/mailings.ex`, `message_actions/`, `schemas/campaign.ex`, `delivery_worker.ex`, `lib/keila_web/controllers/sender_controller.ex`, `templates/campaign/` | A sender with waiting messages cannot be deleted; a bounce is stored in one transaction; invitations are checked again before sending; a newsletter missed during a hold can be planned or sent from the editor |
| `lib/keila/contacts/contacts.ex`, `import.ex`, `query.ex`, `lib/keila_web/controllers/segment_controller.ex`, `api/controllers/api_segment_controller.ex`, `live/segment_edit_live.ex` | A segment of a campaign that is not sent yet cannot be deleted; the CSV import takes only "active" as active and keeps the limits of a registration; the complaint filter uses the right field |
| `lib/keila/application.ex` | Old project export folders are removed at start |
| `lib/keila/application.ex` | Supervisor for fetches from outside addresses (`Keila.SafeFetch`, ADR 0038, one line) |
| `lib/keila_web/live/sender_edit_live.ex` | "Check connection" submits the form to `Keila.Mailings.ConnectionCheck` without saving |
| `lib/keila_web/controllers/campaign_controller.ex`, `content_template_controller.ex`, `sender_controller.ex`, `lib/keila_web/live/campaign_edit_live.ex`, `content_template_edit_live.ex`, `sender_edit_live.ex` | The session of a live page holds record IDs only; the editors load the records when they mount, marked |
| `lib/keila/mailings/transactional_message.ex` | Option `private: true`: the message is linked to no contact with the same address and its text is not logged (emails to people who answered an open poll) |
| `lib/keila/mailings/delivery_worker.ex` | The personal link of an answer to an open poll is put in when the email is sent (one call of `Keila.Polls.OpenAnswerLink.fill/1`) |
| `lib/keila_web/templates/sender/_smtp_config.html.heex` | Button "Check connection" (`KeilaWeb.ConnectionCheck`) |
| `lib/keila_web/templates/sender/edit_live.html.heex` | Result of the connection check |
| `lib/keila/mailings/schemas/campaign_settings.ex`, `lib/keila/mailings/campaign_renderer.ex`, `lib/keila/campaign_stats.ex`, `lib/keila_web/templates/campaign/{new,_settings_dialog,stats_live}.html.heex`, `lib/keila_web/controllers/campaign_controller.ex`, `lib/keila_web/api/schemas/mailings_campaign.ex` | Field `tracking` (off, counted, personal; default off); the renderer measures only what `Keila.Tracking.Level` allows, which is nothing yet; no switch in the forms; open and click numbers only for campaigns that have some (marked) |
| `lib/keila_web/helpers/contacts_csv_export.ex` | Text fields of the contact export go through `Keila.Tables.safe_text/1`, so no cell can become a formula |
| `lib/keila_web/controllers/public_form_controller.ex`, `lib/keila_web/templates/public_form/confirm_unsubscribe.html.heex` | Opening an unsubscribe link only shows a page with a button; unsubscribing needs the click or the one-click POST of a mail program |
| `lib/keila_web/templates/public_form_layout/root.html.heex` | Theme logo, name and colours (ADR 0004); brand line without a theme; `lang` attribute |
| `lib/keila_web/templates/template/_edit_hybrid.html.heex` | Header and logo fields of classic layouts (ADR 0010, one component call) |
| `lib/keila_web/templates/template/_empty_state.html.heex` | Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/templates/template/clone.html.heex` | Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/templates/template/edit_live.html.heex` | Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/templates/contact/index.html.heex` | Filled button for a new contact (one class) |
| `lib/keila_web/templates/form/index.html.heex` | Filled button for a new form (one class) |
| `lib/keila_web/templates/sender/index.html.heex` | Filled button for a new sender (one class) |
| `lib/keila_web/templates/template/index.html.heex` | Layouts instead of templates in the interface (ADR 0010); links to the new layout form; the buttons wrap on narrow screens; filled button for a new layout |
| `lib/keila_web/templates/template/new.html.heex` | Theme logo, name and colours (ADR 0004); attachments section; Layouts instead of templates in the interface (ADR 0010) |
| `lib/keila_web/templates/contact/edit.html.heex`, `form/edit_live.html.heex`, `api_key/index.html.heex`, `assets/js/hooks/sortable.js` | Field labels, moving with the keyboard, honest copy feedback; form editor in one column below 1280 px |
| `lib/keila_web/templates/user_admin/index.html.heex` | Button per user to reset the second factor (ADR 0013, one link next to "Login as"); the table scrolls on its own on narrow screens |
| `lib/keila_web/views/campaign_view.ex` | Helpers for attachments and test-mail errors |
| `mix.exs` | Name, version and dependencies (TOTP and QR code for ADR 0013; `wax_` pinned to 0.7.2 for passkeys, ADR 0014; swoosh 1.31 for idna 8; hackney 4.14 or newer for idna 8 and its security fixes; `typst` pinned to 0.4.5 for the archive PDF, ADR 0026; `mint` as a direct dependency and `ical` pinned to 3.2.2 for calendars, ADR 0038) |
| `mix.lock` | Dependency changes |
| `priv/gettext/de/LC_MESSAGES/default.po` | Strings used by our hooks in Keila templates; translated texts of Keila error pages |
| `priv/gettext/default.pot` | Strings used by our hooks in Keila templates; translated texts of Keila error pages |
| `priv/gettext/fr/LC_MESSAGES/default.po` | Strings used by our hooks in Keila templates; translated texts of Keila error pages |
| `priv/gettext/sv/LC_MESSAGES/errors.po` | Header line `X-Generator` removed (no tool name in the catalog) |
| `priv/vendor/keila-icons/logo.svg` | EventLetter mark (default logo) |
| `test/keila/auth/system_mailer_worker_test.exs` | Tests adapted for hooks |
| `test/keila_web/controllers/account_controller_test.exs` | Password change with the current password |
| `test/keila_web/controllers/template_controller_test.exs` | Tests adapted for hooks ("layout" headings, ADR 0010) |
| `test/keila/mailings/message_pruner_test.exs`, `test/support/data_case.ex`, `test/support/conn_case.ex` | Longer time limit for the batch test and its database connection, marked |
| `lib/keila/mailings/campaign_render_worker.ex` | The time limit for rendering one message can be set; the tests allow more on a busy runner, marked |
| `test/support/test_sender_adapter.ex` | Tests adapted for hooks |
| `test/test_helper.exs` | Marked call of `Keila.SandboxIndexes` (`test/support/sandbox_indexes.ex`), so that tests do not wait for the root group of other tests |

## Monthly routine

**Keila day.** The workflow `upstream-check.yml` opens an issue "Upstream Keila
vX.Y.Z available" when Keila has released a version newer than the base version
in `NOTICE.md`. Once a month, and within a week for a security release:

1. Read Keila's changelog and the commits since the last entry.
2. Sort every change as security, fix or feature.
3. Merge the release, cherry-pick single changes, or skip it. Security fixes for
   the red zone are always taken over.
4. Add one entry to [upstream-log.md](upstream-log.md), also for a skipped release.

**Maintenance day.** Once a month, independent of Keila: `mix hex.audit`,
`mix hex.outdated`, `npm audit` in `assets`, check the pinned
`wax_` and its dependencies (`cbor`, `x509`, `asn1_compiler`) and the pinned
`typst` for new versions by hand, rebuild the image on the current
Elixir and Erlang base, update dependencies that have fixes, and publish a patch
release when something relevant to security changed.

**Weekly audit.** The workflow `dependency-audit.yml` runs `mix hex.audit`, `mix_audit` and
`npm audit` (shipped packages in `assets`, without build tools) every Monday.
A finding opens the issue "Dependency audit found issues", or adds a comment to
it while it is open. Packages that `assets` links from `deps` are Hex packages
and are checked by `mix hex.audit` only. Close the issue when the findings are
fixed or judged.

