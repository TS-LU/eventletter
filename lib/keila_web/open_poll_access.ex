defmodule KeilaWeb.OpenPollAccess do
  @moduledoc """
  Cookie, form tokens and limits of the public pages of open date polls. These
  pages do without the general session, whose cookie stays for 30 days.

  ## Cookie

  A personal link is exchanged for an encrypted cookie with the id of the
  answer. It is sent only to `/o` and is valid for two hours. `SameSite=Lax`,
  because the link can be opened from an email.

  The link of the email first gives a cookie for the question whether the answer
  is theirs. It opens nothing else, see `put_email_response/2`.

  ## Form tokens

  Encrypted, because the token of a new answer holds the random key of its
  later personal link. The same form sent twice is therefore stored once. The
  token also holds the terms that the page showed, see `Keila.Polls.Open.shown/2`.

  ## Limits

  Counted per visitor and per poll, apart from the limits of personal links to
  events and other polls (`KeilaWeb.PublicLinks`): a flood on one open poll
  does not block those. The numbers are under
  `config :keila, KeilaWeb.OpenPollAccess`, see `@limits`.

  A visitor is counted by an HMAC of the IP address. Its key is random, exists
  only in memory and changes every day, so no counter can be turned back into an
  address or linked to one of another day. Without a known address
  (`TRUSTED_PROXIES`) only the limits per poll apply.
  """
  import Plug.Conn
  require Logger
  alias Keila.Polls.OpenResponse
  alias KeilaWeb.{Endpoint, LoginBrake}

  @cookie "_eventletter_answer"
  @cookie_path "/o"
  @email_prefix "email:"
  @cookie_max_age 2 * 60 * 60

  @token_secret "open poll form v1"
  @token_max_age 24 * 60 * 60

  @minute 60_000
  @hour 60 * @minute
  @limits [
    views_per_visitor: {120, @minute},
    views_per_poll: {600, @minute},
    answers_per_visitor: {60, @hour},
    answers_per_poll: {300, @hour}
  ]

  # ---------------------------------------------------------------------------
  # Cookie
  # ---------------------------------------------------------------------------

  @doc "Remembers for two hours whose answer is open in this browser."
  @spec put_response(Plug.Conn.t(), OpenResponse.id()) :: Plug.Conn.t()
  def put_response(conn, response_id), do: put_cookie(conn, to_string(response_id))

  @doc """
  Remembers that the link of the email was opened. The answer stays closed until
  the person says that it is theirs.
  """
  @spec put_email_response(Plug.Conn.t(), OpenResponse.id()) :: Plug.Conn.t()
  def put_email_response(conn, response_id),
    do: put_cookie(conn, @email_prefix <> to_string(response_id))

  defp put_cookie(conn, value) do
    put_resp_cookie(
      conn,
      @cookie,
      value,
      [encrypt: true, max_age: @cookie_max_age] ++ cookie_options()
    )
  end

  @doc "The id of the answer that is open in this browser, or `nil`."
  @spec response_id(Plug.Conn.t()) :: String.t() | nil
  def response_id(conn) do
    case cookie(conn) do
      @email_prefix <> _ -> nil
      id -> id
    end
  end

  @doc "The id of the answer whose email link was opened in this browser, or `nil`."
  @spec email_response_id(Plug.Conn.t()) :: String.t() | nil
  def email_response_id(conn) do
    case cookie(conn) do
      @email_prefix <> id -> id
      _ -> nil
    end
  end

  defp cookie(conn), do: fetch_cookies(conn, encrypted: [@cookie]).cookies[@cookie]

  @doc "Forgets the answer."
  @spec delete_response(Plug.Conn.t()) :: Plug.Conn.t()
  def delete_response(conn), do: delete_resp_cookie(conn, @cookie, cookie_options())

  # The app may get plain HTTP from its proxy, so the public address decides.
  defp cookie_options do
    [
      path: @cookie_path,
      http_only: true,
      same_site: "Lax",
      secure: Endpoint.config(:url)[:scheme] == "https"
    ]
  end

  # ---------------------------------------------------------------------------
  # Form tokens
  # ---------------------------------------------------------------------------

  @doc "Token of a form for `subject`, for example `{:new, poll_id, link_key}`."
  @spec form_token(tuple(), list(), integer()) :: String.t()
  def form_token(subject, shown \\ [], now \\ System.system_time(:second)) do
    Phoenix.Token.encrypt(Endpoint, @token_secret, {subject, shown, now}, max_age: :infinity)
  end

  @doc """
  Reads a token: `{:ok, subject, shown}`, or `{:expired, subject, shown}` for a
  page that was open for more than a day. The key of an expired form is still
  known, so that sending it again cannot store a second answer.
  """
  @spec read_form_token(term()) ::
          {:ok, tuple(), list()} | {:expired, tuple(), list()} | :error
  def read_form_token(token) when is_binary(token) do
    case Phoenix.Token.decrypt(Endpoint, @token_secret, token, max_age: :infinity) do
      {:ok, {subject, shown, time}} ->
        if System.system_time(:second) - time > @token_max_age,
          do: {:expired, subject, shown},
          else: {:ok, subject, shown}

      _ ->
        :error
    end
  end

  def read_form_token(_token), do: :error

  # ---------------------------------------------------------------------------
  # Limits
  # ---------------------------------------------------------------------------

  @doc """
  Counts a request and says whether it is within the limits for `kind`
  (`:views` or `:answers`). `subject` names what is counted next to the visitor:
  a poll, an answer, or `nil`.
  """
  @spec within_limits?(Plug.Conn.t(), :views | :answers, String.t() | nil) :: boolean()
  def within_limits?(conn, kind, subject) do
    visitor = visitor(conn)
    if is_nil(visitor), do: warn_unknown_address()

    {per_visitor, per_poll} =
      case kind do
        :views -> {:views_per_visitor, :views_per_poll}
        :answers -> {:answers_per_visitor, :answers_per_poll}
      end

    # The visitor first: who is over the limit does not use up that of the poll.
    (is_nil(visitor) or allowed?(per_visitor, visitor)) and
      (is_nil(subject) or allowed?(per_poll, subject))
  end

  defp allowed?(name, subject) do
    {limit, window} =
      :keila |> Application.get_env(__MODULE__, []) |> Keyword.get(name, @limits[name])

    match?({:ok, _}, ExRated.check_rate("open-poll:#{name}:#{subject}", window, limit))
  end

  defp visitor(conn) do
    if ip = LoginBrake.client_ip(conn),
      do: :hmac |> :crypto.mac(:sha256, visitor_key(), LoginBrake.network(ip)) |> Base.encode64()
  end

  # Not derived from SECRET_KEY_BASE and the date: such a key could be computed
  # again later.
  defp visitor_key do
    today = Date.utc_today()

    case :persistent_term.get(__MODULE__, nil) do
      {^today, key} ->
        key

      _ ->
        key = :crypto.strong_rand_bytes(32)
        :persistent_term.put(__MODULE__, {today, key})
        key
    end
  end

  # At most once an hour.
  defp warn_unknown_address do
    if match?({:ok, _}, ExRated.check_rate("open-poll-no-ip", @hour, 1)) do
      Logger.warning(
        "Open polls cannot limit per visitor: the address is unknown. Set TRUSTED_PROXIES."
      )
    end
  end
end
