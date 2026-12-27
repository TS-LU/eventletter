defmodule KeilaWeb.Router do
  require Keila
  use KeilaWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, {KeilaWeb.LayoutView, :root}
    # Eventletter: an expired sign-in form leads back to the sign-in page
    plug KeilaWeb.LoginCsrfPlug
    plug :put_secure_browser_headers
    plug KeilaWeb.Meta.Plug
    plug KeilaWeb.AuthSession.Plug
    # Eventletter: locked pages of the demo instance (ADR 0021)
    plug KeilaWeb.DemoPlug
    plug KeilaWeb.PutLocalePlug
    plug KeilaWeb.InstanceInfoPlug
    # Eventletter: "What's new" window after an update
    plug KeilaWeb.WhatsNewPlug
  end

  # Eventletter: health and the interface of the instance (ADR 0036). No
  # session, no CSRF token: health is public, the rest needs a key.
  scope "/health", KeilaWeb.InstanceApi do
    get "/live", HealthController, :live
    get "/ready", HealthController, :ready
  end

  scope "/api/admin/v1", KeilaWeb.InstanceApi do
    get "/openapi", Controller, :openapi
    get "/status", Controller, :status
    get "/metrics", Controller, :metrics
    put "/sending", Controller, :sending
    put "/maintenance", Controller, :maintenance
    options "/status", Controller, :preflight
    options "/metrics", Controller, :preflight
    options "/sending", Controller, :preflight
    options "/maintenance", Controller, :preflight
  end

  # Non-authenticated Routes
  scope "/", KeilaWeb do
    pipe_through :browser

    get "/verify-sender/:token", SenderController, :verify_from_token
    get "/verify-sender/c/:token", SenderController, :cancel_verification_from_token
  end

  scope "/" do
    pipe_through :browser

    get "/api", KeilaWeb.ApiDocsController, :show
  end

  # Unauthenticated Routes
  scope "/", KeilaWeb do
    pipe_through [:browser, KeilaWeb.AuthSession.RequireNoAuthPlug]

    get "/auth/login", AuthController, :login
    post "/auth/login", AuthController, :post_login
    get "/auth/register", AuthController, :register
    post "/auth/register", AuthController, :post_register
    get "/auth/activate/:token", AuthController, :activate
    get "/auth/reset", AuthController, :reset
    post "/auth/reset", AuthController, :post_reset
    get "/auth/reset/:token", AuthController, :reset_change_password
    post "/auth/reset/:token", AuthController, :post_reset_change_password

    # Eventletter: code step of the two-factor sign-in (ADR 0013)
    get "/auth/two-factor", TwoFactorController, :code
    post "/auth/two-factor", TwoFactorController, :post_code
    post "/auth/two-factor/setup", TwoFactorController, :post_required_setup

    # Eventletter: passkey at the code step (ADR 0014)
    get "/auth/two-factor/passkey", PasskeyController, :sign_in_options
    post "/auth/two-factor/passkey", PasskeyController, :sign_in

    # Eventletter: sign-in with a passkey alone (ADR 0039)
    post "/auth/passkey/options", PasskeySignInController, :options
    post "/auth/passkey", PasskeySignInController, :create
    post "/auth/passkey/review/:id/remove", PasskeySignInController, :remove
  end

  # Authenticated Routes without activation requirement
  pipeline :activation_not_required do
    plug KeilaWeb.AuthSession.RequireAuthPlug, allow_not_activated: true
  end

  scope "/", KeilaWeb do
    pipe_through [:browser, :activation_not_required]

    get "/auth/activate", AuthController, :activate_required
    post "/auth/activate", AuthController, :post_activate_resend
  end

  # Authenticated Routes without a Project context
  scope "/", KeilaWeb do
    pipe_through [:browser, KeilaWeb.AuthSession.RequireAuthPlug]

    get "/auth/logout", AuthController, :logout

    get "/account", AccountController, :edit
    put "/account", AccountController, :post_edit

    # Eventletter: notes on what changed in each version
    get "/account/whats-new", WhatsNewController, :index

    # Eventletter: copyright, warranty and licence (section 5 (d) of the AGPL)
    get "/account/licence", LicenceController, :index

    # Eventletter: important notes before the start, for administrators (ADR 0033)
    get "/admin/notice", NoticeController, :install
    post "/admin/notice", NoticeController, :acknowledge

    # Eventletter: AI assistants the person connected (ADR 0042)
    get "/account/assistants", McpConnectionController, :index
    post "/account/assistants/:id/delete", McpConnectionController, :delete

    # Eventletter: two-factor sign-in in the account settings (ADR 0013)
    get "/account/two-factor", TwoFactorController, :show
    post "/account/two-factor/setup", TwoFactorController, :post_setup
    post "/account/two-factor/confirm", TwoFactorController, :post_confirm
    post "/account/two-factor/disable", TwoFactorController, :post_disable
    post "/account/two-factor/recovery-codes", TwoFactorController, :post_recovery_codes
    post "/account/two-factor/replace", TwoFactorController, :post_replace

    # Eventletter: passkeys in the account settings (ADR 0014)
    get "/account/two-factor/passkeys/options", PasskeyController, :options
    post "/account/two-factor/passkeys", PasskeyController, :create
    post "/account/two-factor/passkeys/:id/delete", PasskeyController, :delete

    Keila.if_cloud do
      get "/account/onboarding", CloudAccountController, :onboarding
      get "/account/await-subscription", CloudAccountController, :await_subscription
      delete "/account/subscription", CloudAccountController, :delete_subscription

      get "/account/billing", CloudBillingController, :index
    end

    get "/", ProjectController, :index
    get "/projects/new", ProjectController, :new
    post "/projects/new", ProjectController, :post_new

    get "/admin/users", UserAdminController, :index
    # Eventletter: campaign statistics of all projects (ADR 0016)
    get "/admin/campaign-stats", CampaignStatsController, :instance
    get "/admin/users/new", UserAdminController, :new
    post "/admin/users", UserAdminController, :create
    delete "/admin/users", UserAdminController, :delete
    # Eventletter: password again before signing in as someone else
    get "/admin/users/:id/impersonate", UserAdminController, :confirm_impersonate
    post "/admin/users/:id/impersonate", UserAdminController, :impersonate
    get "/admin/users/:id/credits", UserAdminController, :show_credits
    post "/admin/users/:id/credits", UserAdminController, :create_credits

    # Eventletter: administrator removes another user's second factor (ADR 0013)
    get "/admin/users/:id/two-factor-reset", TwoFactorResetController, :show
    post "/admin/users/:id/two-factor-reset", TwoFactorResetController, :create

    Keila.if_cloud do
      get "/admin/users/:id/status", CloudAdminController, :show_user_account_status
      post "/admin/users/:id/status", CloudAdminController, :update_user_account_status
      post "/admin/users/:id/partner", CloudAdminController, :update_user_partner_mode

      get "/partner", CloudPartnerController, :index
      get "/partner/new", CloudPartnerController, :new
      post "/partner", CloudPartnerController, :create
      get "/partner/users/:id/login", CloudPartnerController, :login_as
      post "/partner/users/:id/password", CloudPartnerController, :update_password
      get "/partner/accounts/:id/credits", CloudPartnerController, :show_credits
      post "/partner/accounts/:id/credits", CloudPartnerController, :create_credits

      post "/partner/accounts/:id/allocation",
           CloudPartnerController,
           :update_credit_allocation
    end

    resources "/admin/shared-senders", SharedSenderAdminController
    get "/admin/shared-senders/:id/delete", SharedSenderAdminController, :delete_confirmation

    get "/admin/instance", InstanceAdminController, :show

    # Eventletter: keys of the instance (ADR 0036)
    get "/admin/instance-keys", InstanceKeyController, :index
    post "/admin/instance-keys", InstanceKeyController, :create
    delete "/admin/instance-keys/:id", InstanceKeyController, :delete

    # Eventletter: end the maintenance (ADR 0036)
    get "/admin/maintenance", MaintenanceController, :show
    post "/admin/maintenance", MaintenanceController, :disable

    # Eventletter: release held sending (ADR 0036)
    get "/admin/sending", SendingHoldController, :show
    post "/admin/sending", SendingHoldController, :release

    # Eventletter: page "Backups" (ADR 0020), download of the copy (ADR 0024)
    get "/admin/backups", BackupController, :show
    post "/admin/backups/download", BackupController, :download
  end

  # Authenticated Routes within a Project context
  scope "/", KeilaWeb do
    # Eventletter: what each role may do (ADR 0028)
    pipe_through [
      :browser,
      KeilaWeb.AuthSession.RequireAuthPlug,
      KeilaWeb.ProjectPlug,
      KeilaWeb.EventletterPermissions
    ]

    get "/projects/:project_id", ProjectController, :show
    get "/projects/:project_id/edit", ProjectController, :edit
    put "/projects/:project_id/edit", ProjectController, :post_edit
    get "/projects/:project_id/delete", ProjectController, :delete
    put "/projects/:project_id/delete", ProjectController, :post_delete

    resources "/projects/:project_id/senders", SenderController,
      only: [:index, :new, :edit, :delete]

    get "/projects/:project_id/senders/:id/delete", SenderController, :delete_confirmation

    get "/projects/:project_id/contacts", ContactController, :index
    get "/projects/:project_id/contacts/unsubscribed", ContactController, :index_unsubscribed
    get "/projects/:project_id/contacts/unreachable", ContactController, :index_unreachable
    get "/projects/:project_id/contacts/new", ContactController, :new
    post "/projects/:project_id/contacts/new", ContactController, :post_new
    get "/projects/:project_id/contacts/import", ContactController, :import
    get "/projects/:project_id/contacts/export", ContactController, :export
    get "/projects/:project_id/contacts/:id", ContactController, :edit
    put "/projects/:project_id/contacts/:id", ContactController, :post_edit
    delete "/projects/:project_id/contacts", ContactController, :delete

    get "/projects/:project_id/forms", FormController, :index
    get "/projects/:project_id/forms/new", FormController, :new
    get "/projects/:project_id/forms/:id", FormController, :edit
    # Eventletter: switch the old public address off and on
    post "/projects/:project_id/forms/:id/address", PublicAddressController, :form
    post "/projects/:project_id/campaigns/:id/address", PublicAddressController, :campaign
    post "/projects/:project_id/events/:id/address", PublicAddressController, :event
    delete "/projects/:project_id/forms", FormController, :delete

    get "/projects/:project_id/templates", TemplateController, :index
    get "/projects/:project_id/templates/new", TemplateController, :new
    post "/projects/:project_id/templates/new", TemplateController, :post_new
    get "/projects/:project_id/templates/:id", TemplateController, :edit
    put "/projects/:project_id/templates/:id", TemplateController, :post_edit
    get "/projects/:project_id/templates/:id/clone", TemplateController, :clone
    post "/projects/:project_id/templates/:id/clone", TemplateController, :post_clone
    delete "/projects/:project_id/templates", TemplateController, :delete

    get "/projects/:project_id/segments", SegmentController, :index
    get "/projects/:project_id/segments/new", SegmentController, :new
    post "/projects/:project_id/segments", SegmentController, :create
    get "/projects/:project_id/segments/:id", SegmentController, :edit
    get "/projects/:project_id/segments/:id/contacts_export", SegmentController, :contacts_export
    delete "/projects/:project_id/segments", SegmentController, :delete

    get "/projects/:project_id/campaigns", CampaignController, :index
    get "/projects/:project_id/campaigns/new", CampaignController, :new
    post "/projects/:project_id/campaigns/new", CampaignController, :post_new
    get "/projects/:project_id/campaigns/:id", CampaignController, :edit
    get "/projects/:project_id/campaigns/:id/stats", CampaignController, :stats

    get "/projects/:project_id/campaigns/:id/attachments/:attachment_id",
        CampaignAttachmentController,
        :show

    get "/projects/:project_id/campaigns/:id/view", CampaignController, :view
    get "/projects/:project_id/campaigns/:id/share", CampaignController, :share
    post "/projects/:project_id/campaigns/:id/share", CampaignController, :post_share
    get "/projects/:project_id/campaigns/:id/clone", CampaignController, :clone
    post "/projects/:project_id/campaigns/:id/clone", CampaignController, :post_clone
    delete "/projects/:project_id/campaigns", CampaignController, :delete

    # Events (ADR 0002)
    get "/projects/:project_id/events", EventController, :index
    get "/projects/:project_id/events/new", EventController, :new
    post "/projects/:project_id/events", EventController, :create
    get "/projects/:project_id/events/:id", EventController, :show
    get "/projects/:project_id/events/:id/edit", EventController, :edit
    put "/projects/:project_id/events/:id", EventController, :update
    delete "/projects/:project_id/events/:id", EventController, :delete
    get "/projects/:project_id/events/:id/invite", EventController, :invite
    post "/projects/:project_id/events/:id/invite/preview", EventController, :preview_invite
    post "/projects/:project_id/events/:id/participants", EventController, :add_participants
    post "/projects/:project_id/events/:id/send", EventController, :send_invitations
    post "/projects/:project_id/events/:id/publish", EventController, :open_registration
    post "/projects/:project_id/events/:id/updates", EventController, :send_updates
    post "/projects/:project_id/events/:id/remind", EventController, :remind_now
    get "/projects/:project_id/events/:id/messages/new", EventMessageController, :new
    post "/projects/:project_id/events/:id/messages", EventMessageController, :create
    get "/projects/:project_id/events/:id/messages/:message_id", EventMessageController, :show

    get "/projects/:project_id/events/:id/messages/:message_id/edit",
        EventMessageController,
        :edit

    put "/projects/:project_id/events/:id/messages/:message_id", EventMessageController, :update

    delete "/projects/:project_id/events/:id/messages/:message_id",
           EventMessageController,
           :delete

    post "/projects/:project_id/events/:id/messages/:message_id/test",
         EventMessageController,
         :test

    post "/projects/:project_id/events/:id/messages/:message_id/send",
         EventMessageController,
         :send_message

    get "/projects/:project_id/events/:id/cancel", EventController, :cancel
    post "/projects/:project_id/events/:id/cancel", EventController, :post_cancel
    post "/projects/:project_id/events/:id/archive", EventController, :archive
    post "/projects/:project_id/events/:id/duplicate", EventController, :duplicate
    get "/projects/:project_id/events/:id/export", EventController, :export
    post "/projects/:project_id/events/:id/attachments", EventController, :add_attachment
    get "/projects/:project_id/events/:id/attachments/:file_id", EventController, :attachment

    delete "/projects/:project_id/events/:id/attachments/:file_id",
           EventController,
           :delete_attachment

    post "/projects/:project_id/events/:id/participants/:participant_id/reply",
         EventController,
         :reply

    post "/projects/:project_id/events/:id/participants/:participant_id/revoke",
         EventController,
         :revoke_link

    post "/projects/:project_id/events/:id/participants/:participant_id/delivery",
         EventController,
         :mark_delivery

    delete "/projects/:project_id/events/:id/participants/:participant_id",
           EventController,
           :remove_participant

    post "/projects/:project_id/events/:id/reminders", EventController, :add_reminder

    post "/projects/:project_id/events/:id/reminders/:rule_id/toggle",
         EventController,
         :toggle_reminder

    delete "/projects/:project_id/events/:id/reminders/:rule_id",
           EventController,
           :delete_reminder

    get "/projects/:project_id/events/:id/series/new", EventSeriesController, :new
    post "/projects/:project_id/events/:id/series", EventSeriesController, :create
    post "/projects/:project_id/events/:id/series/skip", EventSeriesController, :skip
    post "/projects/:project_id/events/:id/series/apply", EventSeriesController, :apply
    get "/projects/:project_id/series/:series_id", EventSeriesController, :show
    put "/projects/:project_id/series/:series_id", EventSeriesController, :update

    # Eventletter: email preview, test email and send check (ADR 0009)
    get "/projects/:project_id/events/:id/email-preview", EventEmailController, :show
    post "/projects/:project_id/events/:id/email-preview/test", EventEmailController, :test
    get "/projects/:project_id/events/:id/send", EventSendController, :new

    get "/projects/:project_id/events/:id/attendance", EventController, :attendance
    get "/projects/:project_id/events/:id/attendance/print", EventController, :attendance_print

    post "/projects/:project_id/events/:id/attendance/:participant_id",
         EventController,
         :set_attendance

    # Eventletter: downloads of numbers as CSV and XLSX (ADR 0025)
    get "/projects/:project_id/tables/emails/:id", TableExportController, :campaign
    get "/projects/:project_id/tables/events/:id", TableExportController, :event
    get "/projects/:project_id/tables/date-polls/:id", TableExportController, :poll
    get "/projects/:project_id/tables/dossiers/:id", TableExportController, :dossier
    get "/projects/:project_id/tables/statistics", TableExportController, :statistics

    # Eventletter: the archive PDF (ADR 0026)
    get "/projects/:project_id/archive/emails/:id", ArchiveController, :campaign
    get "/projects/:project_id/archive/events/:id", ArchiveController, :event
    get "/projects/:project_id/archive/date-polls/:id", ArchiveController, :poll
    get "/projects/:project_id/archive/dossiers/:id", ArchiveController, :dossier

    # Eventletter: search in the project (ADR 0040)
    get "/projects/:project_id/search", ProjectSearchController, :index

    # Eventletter: campaign groups and statistics (ADR 0016)
    get "/projects/:project_id/campaign-stats", CampaignStatsController, :project
    get "/projects/:project_id/dossiers", CampaignGroupController, :index
    post "/projects/:project_id/dossiers", CampaignGroupController, :create
    get "/projects/:project_id/dossiers/:id", CampaignGroupController, :show
    put "/projects/:project_id/dossiers/:id", CampaignGroupController, :update
    delete "/projects/:project_id/dossiers/:id", CampaignGroupController, :delete

    put "/projects/:project_id/dossiers/:id/campaigns",
        CampaignGroupController,
        :set_campaigns

    put "/projects/:project_id/dossiers/:id/events", CampaignGroupController, :set_events
    put "/projects/:project_id/dossiers/:id/polls", CampaignGroupController, :set_polls

    # Eventletter: trash (ADR 0015)
    get "/projects/:project_id/trash", TrashController, :index
    post "/projects/:project_id/trash", TrashController, :apply

    resources "/projects/:project_id/event-types", EventTypeController,
      only: [:index, :new, :create, :edit, :update, :delete]

    post "/projects/:project_id/event-types/:id/reminders",
         EventTypeController,
         :add_reminder

    delete "/projects/:project_id/event-types/:id/reminders/:rule_id",
           EventTypeController,
           :delete_reminder

    # Eventletter: send a sent campaign to more recipients
    get "/projects/:project_id/campaigns/:id/resend", CampaignResendController, :show
    post "/projects/:project_id/campaigns/:id/resend/preview", CampaignResendController, :preview
    post "/projects/:project_id/campaigns/:id/resend", CampaignResendController, :create

    # Eventletter: layouts without HTML (ADR 0010, part 3)
    get "/projects/:project_id/layouts/new", LayoutWizardController, :new

    # Eventletter: assistant for a new email (ADR 0022)
    get "/projects/:project_id/assistant/campaign", CampaignAssistantController, :new
    post "/projects/:project_id/assistant/campaign", CampaignAssistantController, :create
    get "/projects/:project_id/assistant/campaign/:id/:step", CampaignAssistantController, :show
    put "/projects/:project_id/assistant/campaign/:id/:step", CampaignAssistantController, :update

    # Eventletter: assistant for a new event (ADR 0022)
    get "/projects/:project_id/assistant/event", EventAssistantController, :new
    post "/projects/:project_id/assistant/event", EventAssistantController, :create
    get "/projects/:project_id/assistant/event/:id/:step", EventAssistantController, :show
    put "/projects/:project_id/assistant/event/:id/:step", EventAssistantController, :update

    # Eventletter: campaign templates (ADR 0010)
    get "/projects/:project_id/content-templates", ContentTemplateController, :index
    get "/projects/:project_id/content-templates/new", ContentTemplateController, :new
    post "/projects/:project_id/content-templates", ContentTemplateController, :create

    get "/projects/:project_id/content-templates/from-drafts",
        ContentTemplateController,
        :drafts

    post "/projects/:project_id/content-templates/from-drafts",
         ContentTemplateController,
         :convert_drafts

    get "/projects/:project_id/content-templates/:id", ContentTemplateController, :edit
    delete "/projects/:project_id/content-templates/:id", ContentTemplateController, :delete

    get "/projects/:project_id/content-templates/:id/files/:file_id",
        ContentTemplateController,
        :file

    post "/projects/:project_id/content-templates/:id/duplicate",
         ContentTemplateController,
         :duplicate

    post "/projects/:project_id/content-templates/:id/campaign",
         ContentTemplateController,
         :create_campaign

    # Eventletter: event templates (ADR 0010)
    get "/projects/:project_id/event-templates", EventTemplateController, :index
    get "/projects/:project_id/event-templates/new", EventTemplateController, :new
    post "/projects/:project_id/event-templates", EventTemplateController, :create
    get "/projects/:project_id/event-templates/:id", EventTemplateController, :edit
    put "/projects/:project_id/event-templates/:id", EventTemplateController, :update
    delete "/projects/:project_id/event-templates/:id", EventTemplateController, :delete

    post "/projects/:project_id/event-templates/:id/duplicate",
         EventTemplateController,
         :duplicate

    post "/projects/:project_id/event-templates/:id/event", EventTemplateController, :create_event
    post "/projects/:project_id/event-templates/:id/files", EventTemplateController, :add_file
    get "/projects/:project_id/event-templates/:id/files/:file_id", EventTemplateController, :file

    delete "/projects/:project_id/event-templates/:id/files/:file_id",
           EventTemplateController,
           :delete_file

    post "/projects/:project_id/events/:id/template", EventTemplateController, :from_event

    # Eventletter: date polls, organiser screens (ADR 0007)
    get "/projects/:project_id/polls", PollController, :index
    get "/projects/:project_id/polls/new", PollController, :new
    post "/projects/:project_id/polls", PollController, :create
    get "/projects/:project_id/polls/:id", PollController, :show
    get "/projects/:project_id/polls/:id/edit", PollController, :edit
    put "/projects/:project_id/polls/:id", PollController, :update
    delete "/projects/:project_id/polls/:id", PollController, :delete
    post "/projects/:project_id/polls/:id/open", PollController, :open
    post "/projects/:project_id/polls/:id/close", PollController, :close
    post "/projects/:project_id/polls/:id/event", PollController, :create_event
    get "/projects/:project_id/polls/:id/fix", PollController, :fix
    post "/projects/:project_id/polls/:id/fix", PollController, :post_fix
    post "/projects/:project_id/polls/:id/remind", PollController, :remind_now
    post "/projects/:project_id/polls/:id/archive", PollController, :archive
    post "/projects/:project_id/polls/:id/copy", PollController, :copy
    get "/projects/:project_id/polls/:id/invite", PollController, :invite
    post "/projects/:project_id/polls/:id/participants", PollController, :add_participants
    post "/projects/:project_id/polls/:id/send", PollController, :send_invitations
    get "/projects/:project_id/polls/:id/preview", PollController, :preview
    post "/projects/:project_id/polls/:id/preview/test", PollController, :test_email
    post "/projects/:project_id/polls/:id/start", PollController, :start
    get "/projects/:project_id/polls/:id/export", PollController, :export
    get "/projects/:project_id/polls/:id/roster", PollController, :roster

    get "/projects/:project_id/polls/:id/participants/:participant_id/answers",
        PollController,
        :edit_answers

    post "/projects/:project_id/polls/:id/participants/:participant_id/answers",
         PollController,
         :save_answers

    delete "/projects/:project_id/polls/:id/participants/:participant_id",
           PollController,
           :remove_participant

    post "/projects/:project_id/polls/:id/participants/:participant_id/delivery",
         PollController,
         :mark_delivery

    # Open date polls: the public link and the answers of people without a contact
    get "/projects/:project_id/polls/:id/public_link", PollAnswersController, :confirm_link
    post "/projects/:project_id/polls/:id/public_link", PollAnswersController, :renew_link

    get "/projects/:project_id/polls/:id/open_answers/delete",
        PollAnswersController,
        :confirm_delete_all

    post "/projects/:project_id/polls/:id/open_answers/delete",
         PollAnswersController,
         :delete_all

    get "/projects/:project_id/polls/:id/open_answers/:response_id/delete",
        PollAnswersController,
        :confirm_delete

    post "/projects/:project_id/polls/:id/open_answers/:response_id/delete",
         PollAnswersController,
         :delete

    # Eventletter: end of date polls

    resources "/projects/:project_id/api_keys", ApiKeyController,
      only: [:index, :create, :new, :delete]

    # Eventletter: AI assistants that members connected (ADR 0042)
    post "/projects/:project_id/assistants/:id/delete",
         McpConnectionController,
         :delete_from_project

    get "/projects/:project_id/theme", ThemeController, :edit
    put "/projects/:project_id/theme", ThemeController, :update
    delete "/projects/:project_id/theme/logo", ThemeController, :delete_logo

    # Eventletter: settings of a project in tabs (ADR 0019)
    get "/projects/:project_id/settings", ProjectSettingsController, :index
    get "/projects/:project_id/settings/:tab", ProjectSettingsController, :show
    put "/projects/:project_id/settings/:tab", ProjectSettingsController, :update

    # Eventletter: export of a project as a ZIP file (ADR 0020)
    get "/projects/:project_id/export.zip", ProjectExportController, :show
  end

  # Public Routes
  pipeline :browser_embeddable do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, {KeilaWeb.PublicFormLayoutView, :root}
    plug :put_layout, false
    plug :put_secure_browser_headers, %{"content-security-policy" => "frame-ancestors *"}
    plug KeilaWeb.Meta.Plug
    plug KeilaWeb.PutLocalePlug
  end

  scope "/", KeilaWeb do
    pipe_through [:browser_embeddable]

    get "/forms/:id", PublicFormController, :show
    post "/forms/:id", PublicFormController, :submit
    get "/unsubscribe/:project_id/:message_id/:hmac", PublicFormController, :unsubscribe
    post "/unsubscribe/:project_id/:message_id/:hmac", PublicFormController, :unsubscribe
    get "/double-opt-in/:form_id/:form_params_id/:hmac", PublicFormController, :double_opt_in
    post "/double-opt-in/:form_id/:form_params_id/:hmac", PublicFormController, :double_opt_in

    get "/double-opt-in/:form_id/:form_params_id/:hmac/cancel",
        PublicFormController,
        :cancel_double_opt_in

    post "/double-opt-in/:form_id/:form_params_id/:hmac/cancel",
         PublicFormController,
         :cancel_double_opt_in

    get "/r/:encoded_url/:message_id/:hmac", TrackingController, :track_open
    get "/c/:encoded_url/:message_id/:link_id/:hmac", TrackingController, :track_click
    # Eventletter: counting link, the same for every recipient
    get "/t/c/:link_id/:hmac", TrackingController, :count_click

    get "/archive/:id", PublicCampaignController, :show

    # Eventletter: downloads of campaign files from the archive (ADR 0005)
    get "/archive/:id/attachments/:attachment_id/:token", ArchiveFileController, :show
  end

  # Public event reply pages (ADR 0002)
  pipeline :public_event do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_flash
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :put_root_layout, {KeilaWeb.PublicEventLayoutView, :root}
    plug :put_layout, false
    plug KeilaWeb.Meta.Plug
    plug KeilaWeb.PutLocalePlug
  end

  scope "/e", KeilaWeb do
    pipe_through [:public_event]

    # Not logged: routes with a personal link or token in their parameters

    get "/r/:event_id", PublicEventController, :show
    post "/r/:event_id", PublicEventController, :reply
    get "/r/:event_id/calendar.ics", PublicEventController, :ics
    get "/r/:event_id/files/:id", PublicEventController, :attachment
    # Eventletter: withdraw the consent for special categories of data (ADR 0032)
    post "/r/:event_id/withdraw", PublicEventController, :withdraw_own

    get "/withdraw/:participant_id/:link_version/:hmac", PublicEventController, :withdraw,
      log: false

    post "/withdraw/:participant_id/:link_version/:hmac", PublicEventController, :post_withdraw,
      log: false

    # Eventletter: answers about health and the notice on answers (ADR 0044)
    post "/r/:event_id/forget-health", PublicEventController, :forget_health
    get "/notice/:event_id", PublicEventController, :notice

    # Eventletter: open registration (ADR 0031)
    get "/register/:event_id", PublicRegistrationController, :new
    get "/register/:event_id/privacy", PublicRegistrationController, :privacy
    post "/register/:event_id", PublicRegistrationController, :create
    get "/confirm/:token", PublicRegistrationController, :confirm, log: false
    post "/confirm/:token", PublicRegistrationController, :post_confirm, log: false
    get "/:participant_id/:link_version/:hmac", PublicEventController, :link, log: false
  end

  # Eventletter: public answer pages of date polls (ADR 0007)
  scope "/p", KeilaWeb do
    pipe_through [:public_event]

    # Not logged: the parameters would say what a person answered
    get "/r/:poll_id", PublicPollController, :show, log: false
    post "/r/:poll_id", PublicPollController, :answer, log: false
    post "/r/:poll_id/calendar", PublicPollController, :calendar, log: false
    # Before the link: that route would match it and call the link invalid
    get "/r/:poll_id/calendar", PublicPollController, :calendar_page, log: false
    get "/:participant_id/:link_version/:hmac", PublicPollController, :link, log: false
  end

  # Eventletter: public page of open date polls. No session and no CSRF token
  # of the session: its cookie would stay in the browser of a visitor for 30
  # days. The forms carry a token of their own, see `KeilaWeb.OpenPollAccess`.
  pipeline :open_poll do
    plug :accepts, ["html"]
    plug :put_secure_browser_headers
    plug :put_root_layout, {KeilaWeb.PublicEventLayoutView, :root}
    plug :put_layout, false
    plug KeilaWeb.Meta.Plug
    plug KeilaWeb.PutLocalePlug, session: false
  end

  # Not logged: keys of polls and answers, and what people enter
  scope "/o", KeilaWeb, log: false do
    pipe_through [:open_poll]

    get "/p/:public_key", PublicOpenPollController, :show
    post "/p/:public_key", PublicOpenPollController, :respond
    get "/p/:public_key/privacy", PublicOpenPollController, :privacy
    get "/a/:link_key/:hmac", PublicOpenPollController, :link
    get "/m/:link_key/:hmac", PublicOpenPollController, :email_link
    get "/email", PublicOpenPollController, :email
    post "/email", PublicOpenPollController, :confirm_email
    post "/email/report", PublicOpenPollController, :report
    get "/answer", PublicOpenPollController, :answer
    post "/answer", PublicOpenPollController, :change
    get "/answer/edit", PublicOpenPollController, :edit
    get "/answer/privacy", PublicOpenPollController, :own_privacy
    get "/answer/delete", PublicOpenPollController, :confirm_delete
    post "/answer/delete", PublicOpenPollController, :delete
  end

  # Theme logos and instance fonts (ADR 0004)
  scope "/theme", KeilaWeb do
    get "/logo", ThemeAssetController, :instance_logo
    get "/logo-dark", ThemeAssetController, :instance_logo_dark
    get "/projects/:project_id/logo", ThemeAssetController, :project_logo
    get "/fonts/:kind", ThemeAssetController, :font
  end

  scope "/uploads", KeilaWeb do
    pipe_through :browser

    get "/:filename", LocalFileController, :serve
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :open_api do
    plug OpenApiSpex.Plug.PutApiSpec, module: KeilaWeb.ApiSpec
  end

  scope "/api/v1" do
    pipe_through [:api, :open_api]
    get "/openapi", OpenApiSpex.Plug.RenderSpec, []
  end

  scope "/api/v1", KeilaWeb do
    pipe_through [:api, :open_api]

    resources "/contacts", ApiContactController, only: [:index, :show, :create, :update, :delete]
    patch "/contacts/:id/data", ApiContactController, :update_data
    post "/contacts/:id/data", ApiContactController, :replace_data

    resources "/campaigns", ApiCampaignController,
      only: [:index, :show, :create, :update, :delete]

    post "/campaigns/:id/actions/send", ApiCampaignController, :deliver
    post "/campaigns/:id/actions/schedule", ApiCampaignController, :schedule
    # Eventletter: copy a campaign with its files (ADR 0010)
    post "/campaigns/:id/actions/clone", ApiCampaignCloneController, :create

    resources "/forms", ApiFormController, only: [:index, :show, :create, :update, :delete]
    post "/forms/:id/actions/submit", ApiFormController, :submit

    resources "/segments", ApiSegmentController, only: [:index, :show, :create, :update, :delete]

    resources "/templates", ApiTemplateController,
      only: [:index, :show, :create, :update, :delete]

    resources "/senders", ApiSenderController, only: [:index]

    # Eventletter: event types and events (ADR 0012)
    resources "/event-types", ApiEventTypeController, only: [:index, :show, :create, :update]
    resources "/events", ApiEventController, only: [:index, :show, :create, :update]

    post "/messages", ApiMessageController, :create
    post "/messages/actions/render", ApiMessageController, :render
  end

  # Eventletter: interface for AI assistants (ADR 0041)
  scope "/mcp", KeilaWeb.Mcp do
    post "/", Controller, :handle
    get "/", Controller, :not_allowed
    delete "/", Controller, :not_allowed
  end

  # Eventletter: sign-in of AI assistants (ADR 0042). The address of the
  # interface may follow the well-known path (RFC 9728).
  scope "/", KeilaWeb.Mcp do
    get "/.well-known/oauth-protected-resource", OauthController, :resource
    get "/.well-known/oauth-protected-resource/mcp", OauthController, :resource
    get "/.well-known/oauth-authorization-server", OauthController, :server
    post "/oauth/token", OauthController, :token
  end

  scope "/oauth/authorize", KeilaWeb do
    pipe_through [:browser, KeilaWeb.Mcp.SignInReturn, KeilaWeb.AuthSession.RequireAuthPlug]

    get "/", McpConnectionController, :new
    post "/", McpConnectionController, :create
  end

  # Webhooks
  scope "/api/webhooks", KeilaWeb do
    pipe_through :api

    post "/senders/ses", SESWebhookController, :webhook

    Keila.if_cloud do
      post "/paddle", CloudPaddleWebhookController, :webhook
    end
  end

  # Enables LiveDashboard only for development
  #
  # If you want to use the LiveDashboard in production, you should put
  # it behind authentication and allow only admins to access it.
  # If your application does not have an admins-only section yet,
  # you can use Plug.BasicAuth to set up some basic authentication
  # as long as you are also using SSL (which you should anyway).
  if Mix.env() in [:dev, :test] do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser
      live_dashboard "/dashboard", metrics: KeilaWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview, base_path: "/dev/mailbox"
    end
  end
end
