# This file is responsible for configuring your application
# and its dependencies with the aid of the Mix.Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :keila, ecto_repos: [Keila.Repo]

config :keila, KeilaWeb.ContactsCsvExport, chunk_size: 100

# Configures the endpoint
config :keila, KeilaWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  secret_key_base: "ipC9dsQLUBKuLmcrKzqB3m1M/Sw/53FcA1xQd1yUKdTSqjlBqL729evTWqqwd6zT",
  render_errors: [
    formats: [html: KeilaWeb.ErrorView, json: KeilaWeb.ErrorView],
    layout: false
  ],
  pubsub_server: Keila.PubSub,
  live_view: [signing_salt: "kH+cT7XL"]

# Configure file uploads and serving of files
config :keila, Keila.Files, adapter: Keila.Files.StorageAdapters.Local

config :keila, Keila.Files.StorageAdapters.Local,
  serve: true,
  dir: "./uploads"

config :esbuild,
  version: "0.17.11",
  default: [
    # Eventletter: the visual editor and its fill-in mode (ADR 0017), passkeys,
    # the button that copies a link and the button that compares a calendar are
    # bundles of their own
    args:
      ~w(js/app.js js/visual-editor.js js/fill-in.js js/passkey.js js/copy-link.js js/calendar-check.js --bundle --target=es2016 --outdir=../priv/static/js),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
  ]

config :tailwind,
  version: "3.4.10",
  default: [
    args: ~w(
       --config=tailwind.config.js
       --input=css/app.scss
       --output=../priv/static/css/app.css
     ),
    cd: Path.expand("../assets", __DIR__)
  ]

config :keila, Keila.Id,
  alphabet: "abcdefghijkmnopqrstuvwxyz23456789ABCDEFGHJKLMNPQRSTUVWXYZ",
  min_len: 8

config :keila, Keila.Mailings,
  # Minimum offset in seconds between current time and allowed scheduling time
  min_campaign_schedule_offset: 300,
  # Set Precedence: Bulk header
  enable_precedence_header: true,
  # Message bodies are retained for 30 days by default
  message_retention_days: 30

config :keila, Keila.Mailings.SenderAdapters,
  adapters: [
    Keila.Mailings.SenderAdapters.SMTP,
    Keila.Mailings.SenderAdapters.Sendgrid,
    Keila.Mailings.SenderAdapters.SES,
    Keila.Mailings.SenderAdapters.Mailgun,
    Keila.Mailings.SenderAdapters.Postmark
  ],
  shared_adapters: [
    Keila.Mailings.SenderAdapters.Shared.SES
  ]

# Eventletter: open date polls. On purpose there is no environment variable
# for them.
config :keila, Keila.Polls.Open, enabled: true

# The module with the privacy notice of open date polls. Without one, their
# public page takes no answers, see KeilaWeb.OpenPollNotice.
config :keila, KeilaWeb.OpenPollNotice, texts: KeilaWeb.OpenPollNotice.Texts

# Eventletter: comparing a date poll with a personal calendar (ADR 0038) is off
# until whoever runs the instance switches it on with POLLS_CALENDAR_CHECK.
config :keila, Keila.Polls.CalendarCheck, enabled: false

# Counters of requests are kept for less than a day. The longest window is an hour.
config :ex_rated, timeout: 23 * 60 * 60 * 1_000

config :keila, Keila.Accounts,
  # Disable sending quotas by default
  credits_enabled: false

# Eventletter: no captcha unless keys are configured, see config/runtime.exs

# Configures Elixir's Logger
config :logger, :console,
  format: "$dateT$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Eventletter: keep sign-in codes, recovery codes, access codes and link
# tokens, and what people answer about an event, out of the request log
# ("[FILTERED]"). Keys are matched by substring.
config :phoenix,
       :filter_parameters,
       ~w(password code secret token recovery hmac api_key access_key calendar_url
         answers guest_names consents questions)

config :keila, Oban,
  queues: [
    mailer: 100,
    system_mailer: 5,
    campaign_renderer: 2,
    campaign_scheduler: 1,
    system: 1
  ],
  repo: Keila.Repo,
  plugins: [
    {Oban.Pruner, max_age: 1800},
    {Oban.Lifeline, rescue_after: :timer.minutes(10)},
    {Oban.Cron,
     crontab: [
       {"* * * * *", Keila.Mailings.DeliverScheduledCampaignsWorker},
       {"* * * * *", Keila.Mailings.CampaignRenderRescueWorker},
       {"1 0 * * *", Keila.Instance.UpdateCronWorker},
       {"0 0 * * *", Keila.Mailings.MessagePruner},
       {"*/15 * * * *", Keila.Events.ReminderWorker},
       # Eventletter: returned emails from a mailbox, if one is configured
       {"*/10 * * * *", Keila.Bounces.Worker},
       # Eventletter: tell organisers about new answers, at most hourly per poll
       {"*/5 * * * *", Keila.Polls.OrganizerNoticeWorker},
       # Eventletter: remove expired open registrations (ADR 0031)
       {"7 * * * *", Keila.Events.RegistrationPurgeWorker},
       # Eventletter: delete the answers of open polls after their time
       {"37 * * * *", Keila.Polls.OpenPurgeWorker},
       # Eventletter: erase registrations after the retention period (ADR 0032)
       {"20 3 * * *", Keila.Events.RetentionWorker},
       # Eventletter: delete the answers of polls after the period of the project
       {"25 3 * * *", Keila.Polls.RetentionWorker},
       {"30 2 * * *", Keila.Events.SeriesWorker},
       # Eventletter: empty expired trash entries (ADR 0015)
       {"45 2 * * *", Keila.Trash.PurgeWorker},
       # Eventletter: history of polls after twelve months
       {"55 2 * * *", Keila.Polls.HistoryPurgeWorker},
       # Eventletter: reduce old opens and clicks to sums
       {"15 3 * * *", Keila.Tracking.RetentionWorker},
       # Eventletter: history of instance keys (ADR 0036)
       {"35 3 * * *", Keila.InstanceKeys.PurgeWorker},
       # Eventletter: log of backup downloads (ADR 0024)
       {"40 3 * * *", Keila.BackupDownload.PurgeWorker},
       # Eventletter: ended connections of AI assistants (ADR 0042)
       {"50 3 * * *", Keila.Mcp.PurgeWorker}
     ]}
  ]

# Use Timezone database
config :elixir, :time_zone_database, Tz.TimeZoneDatabase

# Add tsv MIME type
config :mime, :types, %{
  "text/tab-separated-values" => ["tsv"]
}

# Configure locales
config :keila, KeilaWeb.Gettext,
  default_locale: "en",
  locales: ["de", "en", "es", "fr", "hu", "it", "lb", "bg", "pt_BR", "sv"]

config :ex_cldr,
  default_backend: Keila.Cldr

config(:keila, Keila.Auth.Emails, from_email: "keila@localhost")

config :swoosh, :api_client, Swoosh.ApiClient.Req

# Link to the source code shown in the footer (AGPL-3.0 section 13).
# Overridden at runtime by SOURCE_CODE_URL.
config :keila, :source_code_url, "https://github.com/TS-LU/eventletter"

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

if System.get_env("KEILA_CLOUD") in ["1", "true", "TRUE"] do
  import_config "../extra/keila_cloud/config/cloud_config.exs"
end
