defmodule KeilaWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :keila

  # The session will be stored in the cookie and signed,
  # this means its contents can be read but not tampered with.
  # Set :encryption_salt if you would also like to encrypt it.
  @session_options [
    store: :cookie,
    key: "_keila_key",
    signing_salt: "BnY3eUkO",
    # Eventletter: the cookie outlives the browser, as long as the longest
    # session (KeilaWeb.AuthSession.Lifetime)
    max_age: 30 * 24 * 60 * 60
  ]

  socket "/socket", KeilaWeb.UserSocket,
    websocket: true,
    longpoll: false

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  # Serve at "/" the static files from "priv/static" directory.
  #
  # You should set gzip to true if you are running phx.digest
  # when deploying your static files in production.
  plug Plug.Static,
    at: "/",
    from: :keila,
    gzip: true,
    only: ~w(css fonts images js social-icons favicon.ico robots.txt downloads api vendor)

  # Code reloading can be explicitly enabled under the
  # :code_reloader configuration of your endpoint.
  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :keila
  end

  plug Phoenix.LiveDashboard.RequestLogger,
    param_key: "request_logger",
    cookie_key: "request_logger"

  plug Plug.RequestId

  plug Plug.Telemetry,
    event_prefix: [:phoenix, :endpoint],
    log: {__MODULE__, :request_log_level, []}

  # Eventletter: why the live connection was refused (URL_ADDITIONAL_ORIGINS)
  plug KeilaWeb.LiveOriginPlug

  # Eventletter: requests to the instance interface stay small (ADR 0036)
  @instance_api_parsers Plug.Parsers.init(
                          parsers: [
                            :urlencoded,
                            {:multipart, length: 4096, file_length: 4096},
                            :json
                          ],
                          pass: ["*/*"],
                          length: 4096,
                          json_decoder: Jason
                        )
  plug :parse_instance_api

  # Eventletter: and so do messages of AI assistants (ADR 0041)
  @mcp_parsers Plug.Parsers.init(
                 parsers: [:json],
                 pass: ["*/*"],
                 length: 65_536,
                 json_decoder: Jason
               )
  @oauth_parsers Plug.Parsers.init(parsers: [:urlencoded], pass: ["*/*"], length: 32_768)
  plug :parse_mcp

  plug Plug.Parsers,
    # Uploaded files may be up to 12 MB together, which allows event attachments
    # of up to 10 MB. Form fields are held in memory and limited to 1 MB, as in
    # other forms. JSON bodies, as sent to the API, may be up to 8 MB.
    parsers: [
      :urlencoded,
      {:multipart, length: 1_000_000, file_length: 12_000_000},
      {:json, length: 8_000_000}
    ],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug :browser_session
  # Eventletter: maintenance mode (ADR 0036)
  plug KeilaWeb.MaintenancePlug
  plug KeilaWeb.Router

  # Eventletter: personal links of polls and events stay out of the request log.
  # Whoever has one sees and changes the person's answer.
  @doc false
  def request_log_level(%{path_info: ["p", _participant_id, _link_version, _hmac]}), do: false
  def request_log_level(%{path_info: ["e", "withdraw", _id, _link_version, _hmac]}), do: false
  def request_log_level(%{path_info: ["e", "confirm", _token]}), do: false

  def request_log_level(%{path_info: ["e", first, _link_version, _hmac]})
      when first not in ["r", "register"],
      do: false

  def request_log_level(%{path_info: ["o" | _]}), do: false
  def request_log_level(_conn), do: :info

  # Eventletter: a secure cookie when the public address uses HTTPS
  @session Plug.Session.init(@session_options)
  @secure_session Plug.Session.init(Keyword.put(@session_options, :secure, true))

  defp browser_session(conn, _) do
    opts = if config(:url)[:scheme] == "https", do: @secure_session, else: @session
    Plug.Session.call(conn, opts)
  end

  defp parse_instance_api(%{path_info: ["api", "admin" | _]} = conn, _),
    do: Plug.Parsers.call(conn, @instance_api_parsers)

  defp parse_instance_api(conn, _), do: conn

  defp parse_mcp(%{path_info: ["mcp" | _]} = conn, _), do: Plug.Parsers.call(conn, @mcp_parsers)

  defp parse_mcp(%{path_info: ["oauth" | _]} = conn, _),
    do: Plug.Parsers.call(conn, @oauth_parsers)

  defp parse_mcp(conn, _), do: conn
end
