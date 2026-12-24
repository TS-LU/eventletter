import Config
require Logger
require Keila
:ok = Application.ensure_started(:logger)
{:ok, _} = Application.ensure_all_started(:tls_certificate_check)

exit_from_exception = fn exception, message ->
  Logger.error(Exception.message(exception))
  Logger.error(message)
  Logger.flush()
  System.halt(1)
end

maybe_to_int = fn
  string when string not in [nil, ""] -> String.to_integer(string)
  _ -> nil
end

put_if_not_empty = fn
  enumerable, key, value when value not in [nil, ""] -> put_in(enumerable, [key], value)
  enumerable, _, _ -> enumerable
end

if config_env() == :prod do
  # Database
  try do
    db_url = System.fetch_env!("DB_URL")
    ssl = System.get_env("DB_ENABLE_SSL") in [1, "1", "true", "TRUE"]

    ssl_opts =
      []
      |> then(fn opts ->
        verify_peer? = System.get_env("DB_VERIFY_SSL_HOST", "TRUE") in [1, "1", "true", "TRUE"]

        if verify_peer? do
          Keyword.put(opts, :verify, :verify_peer)
        else
          Keyword.put(opts, :verify, :verify_none)
        end
      end)
      |> then(fn opts ->
        ca_cert_pem = System.get_env("DB_CA_CERT")

        cacerts =
          if ca_cert_pem not in [nil, ""] do
            ca_cert_pem
            |> :public_key.pem_decode()
            |> Enum.map(fn {_, der_or_encrypted_der, _} -> der_or_encrypted_der end)
          end

        if cacerts do
          Keyword.put(opts, :cacerts, cacerts)
        else
          opts
        end
      end)

    # Database prefix
    db_schema = System.get_env("DB_SCHEMA")

    if db_schema not in [nil, ""] do
      config :keila, Keila.Repo,
        migration_default_prefix: db_schema,
        parameters: [search_path: db_schema]

      config :keila, Oban, prefix: db_schema
    end

    # Eventletter: the most SMTP connections this instance holds open at the same
    # time. Delivery jobs of campaigns and system emails wait for a free slot. The
    # system emails keep one connection of their own, so that sign-in and notices
    # work while a campaign is sent (queues `mailer` and `system_mailer`).
    smtp_max_connections =
      case (System.get_env("SMTP_MAX_CONNECTIONS") || "")
           |> String.trim()
           |> then(&if &1 == "", do: "3", else: &1)
           |> Integer.parse() do
        {value, ""} when value in 1..5 ->
          value

        _other ->
          raise "SMTP_MAX_CONNECTIONS must be a whole number from 1 to 5"
      end

    config :keila, Oban, queues: [mailer: max(smtp_max_connections - 1, 1), system_mailer: 1]

    config :keila, Keila.Repo,
      url: db_url,
      ssl: ssl,
      ssl_opts: ssl_opts
  rescue
    e ->
      exit_from_exception.(e, """
      You must provide the DB_URL environment variable in the format:
      postgres://user:password/database
      """)
  end

  # System Mailer
  try do
    mailer_type = System.get_env("MAILER_TYPE") || "smtp"

    config =
      case mailer_type do
        "smtp" ->
          host = System.fetch_env!("MAILER_SMTP_HOST")
          port = System.get_env("MAILER_SMTP_PORT", "587") |> maybe_to_int.()

          from_email = System.fetch_env!("MAILER_SMTP_FROM_EMAIL")
          user = System.get_env("MAILER_SMTP_USER") || from_email

          auth_method =
            case System.get_env("MAILER_SMTP_AUTH_METHOD", "auto") |> String.downcase() do
              "password" -> :password
              "none" -> :none
              "auto" -> :default
            end

          password = if auth_method != :none, do: System.fetch_env!("MAILER_SMTP_PASSWORD")

          tls_mode =
            case System.get_env("MAILER_SMTP_TLS_MODE", "") |> String.downcase() do
              "tls" ->
                :tls

              "starttls" ->
                :starttls

              "none" ->
                :none

              "auto" ->
                :auto

              "" ->
                cond do
                  System.get_env("MAILER_ENABLE_SSL", "FALSE") in ["1", "true", "TRUE"] ->
                    :tls

                  System.get_env("MAILER_ENABLE_STARTTLS") in ["1", "true", "TRUE"] ->
                    :starttls

                  true ->
                    :auto
                end
            end
            |> case do
              :auto -> if port == 465, do: :tls, else: :starttls
              tls_mode -> tls_mode
            end

          verify_peer? =
            System.get_env("MAILER_SMTP_VERIFY_SSL_HOST", "TRUE") in [1, "1", "true", "TRUE"]

          ca_cert_pem = System.get_env("MAILER_SMTP_CA_CERT")

          tls_options =
            cond do
              not verify_peer? ->
                [verify: :verify_none]

              ca_cert_pem not in [nil, ""] ->
                cacerts =
                  ca_cert_pem
                  |> :public_key.pem_decode()
                  |> Enum.map(fn {_, der_or_encrypted_der, _} -> der_or_encrypted_der end)

                # Only trust the given CA, not the public CAs from tls_certificate_check
                :tls_certificate_check.options(host)
                |> Keyword.put(:cacerts, cacerts)
                |> Keyword.delete(:partial_chain)

              true ->
                :tls_certificate_check.options(host)
            end

          [
            adapter: Swoosh.Adapters.SMTP,
            relay: host,
            from_email: from_email
          ]
          |> put_if_not_empty.(:username, user)
          |> put_if_not_empty.(:password, password)
          |> put_if_not_empty.(:port, port)
          |> then(fn config ->
            case auth_method do
              :password -> Keyword.put(config, :auth, :always)
              :none -> Keyword.put(config, :auth, :never)
              :default -> config
            end
          end)
          |> then(fn config ->
            case tls_mode do
              :tls ->
                config
                |> Keyword.put(:ssl, true)
                |> Keyword.put(:sockopts, tls_options)

              :starttls ->
                config
                |> Keyword.put(:tls, :always)
                |> Keyword.put(:tls_options, tls_options)

              :none ->
                config
                |> Keyword.put(:tls, :never)
                |> Keyword.put(:ssl, false)
            end
          end)
      end

    config(:keila, Keila.Auth.Emails, config)
  rescue
    e ->
      exit_from_exception.(e, """
      You must configure a mailer for system emails.

      Use the following environment variables:
      - MAILER_TYPE (defaults to "smtp")
      - MAILER_SMTP_HOST (required)
      - MAILER_SMTP_FROM_EMAIL (required)
      - MAILER_SMTP_USER (optional, defaults to MAILER_SMTP_FROM_EMAIL)
      - MAILER_SMTP_PASSWORD (required unless MAILER_SMTP_AUTH_METHOD=none)
      - MAILER_SMTP_PORT (optional, defaults to 587)
      - MAILER_SMTP_AUTH_METHOD (optional, defaults to "auto", options: "password", "none", "auto")
      - MAILER_SMTP_TLS_MODE (optional, defaults to "auto", options: "tls", "starttls", "none", "auto")
        "auto" uses "tls" on port 465 and "starttls" on all other ports
      - MAILER_SMTP_VERIFY_SSL_HOST (optional, defaults to "TRUE")
      - MAILER_SMTP_CA_CERT (optional, PEM-encoded CA certificate for verifying the SMTP server)
      """)
  end

  # Captcha
  captcha_site_key = System.get_env("CAPTCHA_SITE_KEY") || System.get_env("HCAPTCHA_SITE_KEY")

  captcha_secret_key =
    System.get_env("CAPTCHA_SECRET_KEY") || System.get_env("HCAPTCHA_SECRET_KEY")

  captcha_verify_url =
    System.get_env("CAPTCHA_VERIFY_URL") || System.get_env("CAPTCHA_URL") ||
      System.get_env("HCAPTCHA_URL")

  captcha_script_url = System.get_env("CAPTCHA_SCRIPT_URL")

  if captcha_site_key not in [nil, ""] and captcha_secret_key not in [nil, ""] do
    captcha_provider =
      System.get_env("CAPTCHA_PROVIDER", "hcaptcha")
      |> String.downcase()
      |> case do
        "friendly_captcha" -> :friendly_captcha
        _other -> :hcaptcha
      end

    Logger.info("Using the #{captcha_provider} captcha provider")

    config =
      [
        secret_key: captcha_secret_key,
        site_key: captcha_site_key,
        provider: captcha_provider
      ]
      |> put_if_not_empty.(:verify_url, captcha_verify_url)
      |> put_if_not_empty.(:script_url, captcha_script_url)

    config :keila, KeilaWeb.Captcha, config
  else
    # Eventletter: without both keys there is no captcha
    Logger.info("""
    No captcha is configured, so none is shown and none is checked.
    To use one, set CAPTCHA_SITE_KEY and CAPTCHA_SECRET_KEY, see
    docs/configuration.md.
    """)
  end

  # Secret Key Base
  try do
    secret_key_base = System.fetch_env!("SECRET_KEY_BASE")

    # Eventletter: the session cookie needs 64 bytes. Refuse to start instead
    # of failing on the first request.
    if byte_size(secret_key_base) < 64, do: raise("SECRET_KEY_BASE is too short")

    live_view_salt =
      :crypto.hash(:sha384, secret_key_base <> "live_view_salt") |> Base.url_encode64()

    config(:keila, KeilaWeb.Endpoint,
      secret_key_base: secret_key_base,
      live_view: [signing_salt: live_view_salt]
    )
  rescue
    e ->
      exit_from_exception.(e, """
      You must set SECRET_KEY_BASE.

      This should be a strong secret with a length
      of at least 64 characters.

      One way to create a strong secret is running the following command:
      head -c 48 /dev/urandom | base64
      """)
  end

  # Hashids
  secret_key_base =
    Application.get_env(:keila, KeilaWeb.Endpoint) |> Keyword.fetch!(:secret_key_base)

  hashid_salt =
    case System.get_env("HASHID_SALT") do
      empty when empty in [nil, ""] ->
        Logger.warning("""
        HASHID_SALT is not set, so the built-in value is used. Set your own only
        before the first start of a new installation: changing or adding it later
        breaks the links that are already in use.
        """)

        :crypto.hash(:sha256, secret_key_base <> "hashid_salt") |> Base.url_encode64()

      salt ->
        salt
    end

  config(:keila, Keila.Id, salt: hashid_salt)

  # Main Endpoint
  url_host = System.get_env("URL_HOST")
  url_port = System.get_env("URL_PORT") |> maybe_to_int.()
  url_schema = System.get_env("URL_SCHEMA")
  url_path = System.get_env("URL_PATH")

  url_port =
    cond do
      url_port not in [nil, ""] -> url_port
      url_schema == "https" -> 443
      true -> System.get_env("PORT") |> maybe_to_int.() || 4000
    end

  url_schema =
    cond do
      url_schema not in [nil, ""] -> url_schema
      url_port == 443 -> "https"
      true -> "http"
    end

  if url_host not in [nil, ""] do
    config =
      [host: url_host, scheme: url_schema]
      |> put_if_not_empty.(:port, url_port)
      |> put_if_not_empty.(:path, url_path)

    config(:keila, KeilaWeb.Endpoint, url: config)
  else
    Logger.warning("""
    You have not configured the application URL. Defaulting to http://localhost.

    Use the following environment variables:
    - URL_HOST
    - URL_PORT (defaults to PORT, or to 443 if URL_SCHEMA=https)
    - URL_SCHEMA (defaults to "https" for port 443, otherwise to "http")
    - URL_PATH (defaults to "/")
    """)
  end

  # Eventletter: further addresses for the live parts of the interface
  additional_origins = System.get_env("URL_ADDITIONAL_ORIGINS")

  if check_origin = KeilaWeb.AllowedOrigins.check_origin(url_host, additional_origins) do
    config(:keila, KeilaWeb.Endpoint, check_origin: check_origin)

    if url_schema == "https" and Enum.any?(check_origin, &String.starts_with?(&1, "http://")) do
      Logger.warning("""
      URL_ADDITIONAL_ORIGINS contains an http address while URL_SCHEMA is https.
      The session cookie is only sent over https, so nobody can sign in there.
      """)
    end
  end

  # File Storage
  user_content_dir = System.get_env("USER_CONTENT_DIR")

  default_user_content_dir =
    Application.get_env(:keila, Keila.Files.StorageAdapters.Local, []) |> Keyword.get(:dir)

  if user_content_dir not in [nil, ""] do
    config(:keila, Keila.Files.StorageAdapters.Local, dir: user_content_dir)
  else
    Logger.warning("""
    You have not configured a directory for user uploads.
    Default directory "#{default_user_content_dir}" will be used.

    If want to store uploads in a different directory you can set
    USER_CONTENT_DIR
    """)
  end

  user_content_base_url = System.get_env("USER_CONTENT_BASE_URL")

  if user_content_base_url not in [nil, ""] do
    config(:keila, Keila.Files.StorageAdapters.Local, serve: false)
    config(:keila, Keila.Files.StorageAdapters.Local, base_url: user_content_base_url)
  else
    config(:keila, Keila.Files.StorageAdapters.Local, serve: true)

    Logger.warning("""
    You have not configured a separate URL for untrusted content uploaded by
    users.

    If you serve user uploads on a different domain, you can set
    USER_CONTENT_BASE_URL
    """)
  end

  # Application Port
  port = System.get_env("PORT") |> maybe_to_int.()

  if not is_nil(port) do
    config(:keila, KeilaWeb.Endpoint, http: [port: port])
  else
    Logger.info("""
    PORT environment variable unset. Running on port 4000.
    """)
  end

  # Deployment
  config :keila,
    # Disable registration of new users via the UI
    registration_disabled:
      System.get_env("DISABLE_REGISTRATION") not in [nil, "", "0", "false", "FALSE"],
    # Disable creation of Senders not using SharedSenders.
    sender_creation_disabled:
      System.get_env("DISABLE_SENDER_CREATION") not in [nil, "", "0", "false", "FALSE"]

  # Enable sending quotas
  config :keila, Keila.Accounts,
    credits_enabled: System.get_env("ENABLE_QUOTAS") in [1, "1", "true", "TRUE"]

  # Eventletter: SNS topics the SES webhook accepts; empty accepts every topic
  config :keila,
         :ses_sns_topic_arns,
         String.split(System.get_env("SES_SNS_TOPIC_ARNS", ""), [",", " "], trim: true)

  # Eventletter: once a day the server asks GitHub for new releases of
  # EventLetter. DISABLE_UPDATE_CHECK=true turns this off.
  config :keila,
         :update_checks_enabled,
         System.get_env("DISABLE_UPDATE_CHECK") in [nil, "", "0", "false", "FALSE"]

  # Eventletter: comparing a date poll with a personal calendar (ADR 0038). Off
  # unless it is set, see docs/operator-duties.md.
  config :keila, Keila.Polls.CalendarCheck,
    enabled: System.get_env("POLLS_CALENDAR_CHECK") in ["1", "true", "TRUE"]

  # Eventletter: the loosest level of exports ("off", "summary" or "full") and
  # the days deleted items stay in the trash (ADR 0025).
  config :keila, Keila.Exports, level: System.get_env("EXPORTS")
  trash_days = System.get_env("TRASH_DAYS")

  if trash_days not in [nil, ""] and
       not match?({days, ""} when days >= 1, Integer.parse(trash_days)) do
    raise "TRASH_DAYS must be a positive number of days"
  end

  config :keila, Keila.Trash, days: trash_days

  # Eventletter: mailbox whose returned emails are read through IMAP (Keila.Bounces).
  bounce_host = System.get_env("BOUNCE_IMAP_HOST", "") |> String.trim()

  if bounce_host != "" do
    bounce_setting = fn name ->
      case System.get_env(name) do
        value when value not in [nil, ""] -> value
        _ -> raise "#{name} is required when BOUNCE_IMAP_HOST is set"
      end
    end

    bounce_port =
      case System.get_env("BOUNCE_IMAP_PORT", "") |> String.trim() do
        "" ->
          993

        value ->
          case Integer.parse(value) do
            {port, ""} when port in 1..65_535 -> port
            _ -> raise "BOUNCE_IMAP_PORT must be a port number"
          end
      end

    bounce_folder =
      case System.get_env("BOUNCE_IMAP_FOLDER") do
        value when value not in [nil, ""] -> value
        _ -> "INBOX"
      end

    config :keila, Keila.Bounces,
      host: bounce_host,
      port: bounce_port,
      user: bounce_setting.("BOUNCE_IMAP_USER"),
      password: bounce_setting.("BOUNCE_IMAP_PASSWORD"),
      folder: bounce_folder
  end

  # Eventletter: minutes by which all cron jobs run later (0 to 1439).
  config :keila, :cron_offset_minutes, System.get_env("CRON_OFFSET_MINUTES")

  # Eventletter: interfaces for monitoring and operation (ADR 0036).
  admin_number = fn name, default, min ->
    case System.get_env(name, "") |> String.trim() do
      "" ->
        default

      value ->
        case Integer.parse(value) do
          {number, ""} when number >= min -> number
          _ -> raise "#{name} must be a whole number from #{min}, got: #{inspect(value)}"
        end
    end
  end

  health_endpoints =
    case System.get_env("HEALTH_ENDPOINTS", "") |> String.trim() |> String.downcase() do
      value when value in ["", "all"] -> :all
      "live" -> :live
      "off" -> :off
      other -> raise "HEALTH_ENDPOINTS must be all, live or off, got: #{inspect(other)}"
    end

  config :keila, Keila.Operations.Health, endpoints: health_endpoints

  config :keila, Keila.Operations.Sending,
    start_held: System.get_env("SENDING_START_HELD") in ["1", "true", "TRUE"]

  config :keila, Keila.InstanceKeys,
    enabled: System.get_env("ADMIN_API_ENABLED") in ["1", "true", "TRUE"],
    rate_limit_per_minute: admin_number.("ADMIN_API_RATE_LIMIT_PER_MINUTE", 60, 0),
    log_days: admin_number.("ADMIN_API_LOG_DAYS", 180, 1)

  # Interface for AI assistants (ADR 0041)
  config :keila, Keila.Mcp,
    enabled: System.get_env("MCP_ENABLED") in ["1", "true", "TRUE"],
    personal_data: System.get_env("MCP_PERSONAL_DATA") in ["1", "true", "TRUE"],
    rate_limit_per_minute: admin_number.("MCP_RATE_LIMIT_PER_MINUTE", 60, 0),
    client_hosts:
      (System.get_env("MCP_CLIENT_HOSTS") || "claude.ai,chatgpt.com")
      |> String.downcase()
      |> String.split([",", " "], trim: true)

  # Instance theme (ADR 0004). Projects can override these values.
  theme =
    [
      name: System.get_env("THEME_NAME"),
      accent_color: System.get_env("THEME_ACCENT_COLOR"),
      accent_dark_color: System.get_env("THEME_ACCENT_DARK_COLOR"),
      accent_text_color: System.get_env("THEME_ACCENT_TEXT_COLOR"),
      heading_font: System.get_env("THEME_HEADING_FONT"),
      body_font: System.get_env("THEME_BODY_FONT"),
      logo_file: System.get_env("THEME_LOGO_FILE"),
      logo_dark_file: System.get_env("THEME_LOGO_DARK_FILE"),
      heading_font_file: System.get_env("THEME_HEADING_FONT_FILE"),
      body_font_file: System.get_env("THEME_BODY_FONT_FILE")
    ]
    |> Enum.reject(fn {_key, value} -> value in [nil, ""] end)

  config :keila, Keila.Themes, theme

  # Two-factor sign-in (ADR 0013): optional (default), required or off.
  two_factor_mode =
    case System.get_env("TWO_FACTOR", "") |> String.trim() |> String.downcase() do
      value when value in ["", "optional"] -> :optional
      "required" -> :required
      "off" -> :off
      other -> raise "TWO_FACTOR must be optional, required or off, got: #{inspect(other)}"
    end

  config :keila, Keila.TwoFactor, mode: two_factor_mode

  # Brake for wrong passwords (ADR 0013): reverse proxies whose
  # X-Forwarded-For header is trusted for the visitor's IP address.
  trusted_proxies =
    System.get_env("TRUSTED_PROXIES", "127.0.0.1,::1")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)

  config :keila, KeilaWeb.LoginBrake, trusted_proxies: trusted_proxies

  # Length of a session with "Stay signed in on this device", and the
  # longest a session can last after sign-in (at most 30 days, the lifetime
  # of the cookie).
  session_days = fn name, default ->
    case System.get_env(name, "") |> String.trim() do
      "" ->
        default

      value ->
        case Integer.parse(value) do
          {days, ""} when days in 1..30 -> days
          _ -> raise "#{name} must be a number of days from 1 to 30, got: #{inspect(value)}"
        end
    end
  end

  config :keila, KeilaWeb.AuthSession.Lifetime,
    days: session_days.("SESSION_DAYS", 14),
    max_days: session_days.("SESSION_MAX_DAYS", 30)

  # Link to the source code of this instance (AGPL-3.0 section 13).
  # Set SOURCE_CODE_URL when you run a modified version.
  source_code_url =
    case System.get_env("SOURCE_CODE_URL") do
      url when url in [nil, ""] -> "https://github.com/TS-LU/eventletter"
      url -> url
    end

  config :keila, :source_code_url, source_code_url

  # Disable tz auto-update check
  if System.get_env("DISABLE_TZDATA_UPDATES") in [1, "1", "true", "TRUE"] do
    config :keila, :disable_tz_updates, true
  end

  # Precedence Bulk Header
  if System.get_env("DISABLE_PRECEDENCE_HEADER") in [1, "1", "true", "TRUE"] do
    config(:keila, Keila.Mailings, enable_precedence_header: false)
  end

  # How long the backups of this instance are kept. The privacy notice of the
  # open registration says that deleted data are overwritten in the backups
  # after this time (ADR 0032). Use the value of the backup script.
  backup_keep_days =
    case Integer.parse(System.get_env("BACKUP_KEEP_DAYS") || "7") do
      {days, ""} when days > 0 -> days
      _ -> 7
    end

  config :keila, :backup_keep_days, backup_keep_days

  # Terms of use of the operator, shown at the registration of an account
  # (ADR 0033). A Markdown file; without it there is no such step.
  config :keila, Keila.Notices, terms_file: System.get_env("TERMS_FILE")

  # Set where somebody else runs the instance for its customer. The notes before
  # the start then address the person who manages the instance, not an operator.
  config :keila, Keila.Notices,
    managed: System.get_env("MANAGED_SERVICE") in ["1", "true", "TRUE"]

  # Message body retention
  message_retention_days =
    System.get_env("MESSAGE_RETENTION_DAYS") |> maybe_to_int.()

  # Eventletter: a negative period would remove mail that is being sent
  if is_integer(message_retention_days) and message_retention_days < 0 do
    raise "MESSAGE_RETENTION_DAYS must be zero or a positive number of days"
  end

  if message_retention_days do
    config :keila, Keila.Mailings, message_retention_days: message_retention_days
  end

  # Default to info messages in production
  case System.get_env("LOG_LEVEL") do
    level when level in ["info", "error", "debug"] ->
      config :logger, level: String.to_existing_atom(level)

    _ ->
      config :logger, level: :info
  end
end

if config_env() == :test do
  db_url = System.get_env("DB_URL")

  if db_url do
    db_url = db_url <> "#{System.get_env("MIX_TEST_PARTITION")}"
    config(:keila, Keila.Repo, url: db_url)
  end
end

Keila.if_cloud do
  use KeilaCloud.RuntimeConfig
end
