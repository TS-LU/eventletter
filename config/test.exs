import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
# URL can be overwritten with the DB_URL environment variable.
config :keila, Keila.Repo,
  url:
    "ecto://postgres:postgres@localhost:5432/keila_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  ownership_timeout: 60_000,
  timeout: 60_000,
  pool_size: 16

config :keila, skip_migrations: true

config :keila, KeilaWeb.ContactsCsvExport, chunk_size: 3

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :keila, KeilaWeb.Endpoint,
  http: [port: 4002],
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Eventletter: the test keys of hCaptcha, so that the captcha stays covered
config :keila, KeilaWeb.Captcha,
  secret_key: "0x0000000000000000000000000000000000000000",
  site_key: "10000000-ffff-ffff-ffff-000000000001",
  provider: :hcaptcha

# Configure Swoosh
config :keila, Keila.Mailer, adapter: Swoosh.Adapters.Test

# Configure Argon2 for performance (not security)
config :argon2_elixir, t_cost: 1, m_cost: 8

# The tests use placeholders for the privacy notice of open date polls
config :keila, KeilaWeb.OpenPollNotice, texts: KeilaWeb.OpenPollNoticePlaceholder

# The comparison with a calendar is off unless it is switched on. All tests
# share the counter for the whole instance.
config :keila, Keila.Polls.CalendarCheck, enabled: true
config :keila, Keila.Polls.CalendarLimit, instance: {10_000, :timer.minutes(1)}

# Configure Oban for testing
config :keila, Oban, testing: :manual

# A busy CI runner can take longer than the default for one email
config :keila, Keila.Mailings.CampaignRenderWorker, render_timeout: 60_000

# Allow scheduling campaigns at utc_now
config :keila, Keila.Mailings, min_campaign_schedule_offset: -10

# Only use test and smtp Sender Adapters
config :keila, Keila.Mailings.SenderAdapters,
  adapters: [
    Keila.Mailings.SenderAdapters.SMTP,
    Keila.Mailings.SenderAdapters.SES,
    Keila.TestSenderAdapter
  ]

# Disable sending quotas by default in testing
config :keila, Keila.Accounts, credits_enabled: false

config :keila, KeilaCloud.Billing,
  # Disable subscriptions
  enabled: false,
  # Disable paddle signature verification
  paddle_signature_verification_enabled: false

# The notice before the start would send every administrator of the test
# users to its page; the tests of the notice switch it on.
config :keila, Keila.Notices, install_notice: false
