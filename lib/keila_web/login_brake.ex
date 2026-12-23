defmodule KeilaWeb.LoginBrake do
  @moduledoc """
  The sign-in form and the "forgot password" form with `Keila.LoginThrottle`
  (ADR 0013).

  ## IP address

  Behind a reverse proxy, `conn.remote_ip` is the proxy's address. The IP
  address of the visitor is only taken from the last entry of
  `X-Forwarded-For` when the request comes from a trusted proxy
  (`TRUSTED_PROXIES`, default `127.0.0.1,::1`). Otherwise only the email
  address is counted, so that all visitors behind one proxy do not lock each
  other out. An IPv6 address counts with its whole /64 network, see `network/1`.
  The public login of a demo instance is not counted by its email
  address (ADR 0021).
  """
  use Gettext, backend: KeilaWeb.Gettext.Backend
  require Logger
  alias Keila.{Auth, LoginThrottle}

  @doc """
  Checks the credentials of the sign-in form. Returns `{:ok, user}`,
  `{:locked, minutes}` or `{:error, changeset}`.
  """
  @spec sign_in(Plug.Conn.t(), map()) ::
          {:ok, Auth.User.t()} | {:locked, pos_integer()} | {:error, Ecto.Changeset.t()}
  def sign_in(conn, params) do
    email = (params["email"] || "") |> to_string()
    subjects = subjects(conn, email)

    # The attempt is reserved before the password is checked, so parallel
    # requests cannot try more passwords than the limit.
    case LoginThrottle.reserve(:login, subjects) do
      {:locked, minutes, started} ->
        notify_started(:login, email, started)
        # About as slow as a real password check.
        Argon2.no_user_verify()
        {:locked, minutes}

      :ok ->
        case Auth.find_user_by_credentials(params) do
          {:ok, user} ->
            LoginThrottle.release(:login, subjects)
            {:ok, user}

          {:error, changeset} ->
            results = LoginThrottle.settle_failure(:login, subjects)
            notify_started(:login, email, results)
            locked_or(results, changeset)
        end
    end
  end

  @doc """
  Counts a request of the "forgot password" form. Returns `:ok` or
  `{:locked, minutes}`; no email is sent about this lock.
  """
  @spec reset(Plug.Conn.t(), String.t()) :: :ok | {:locked, pos_integer()}
  def reset(conn, email) do
    subjects = subjects(conn, email)

    case LoginThrottle.reserve(:reset, subjects) do
      :ok ->
        LoginThrottle.settle_failure(:reset, subjects)
        :ok

      {:locked, minutes, _started} ->
        {:locked, minutes}
    end
  end

  @doc "The message for a locked sign-in or password reset."
  @spec message(pos_integer()) :: String.t()
  def message(minutes) do
    dngettext(
      "eventletter",
      "Sign-in is not possible. Please try again in %{count} minute.",
      "Sign-in is not possible. Please try again in %{count} minutes.",
      minutes
    )
  end

  @doc "The IP address of the visitor, or `nil` when it is not known."
  @spec client_ip(Plug.Conn.t()) :: String.t() | nil
  def client_ip(conn) do
    # A proxy may add its own header line instead of appending to the one the
    # visitor sent, so the last entry of the last line counts.
    with true <- trusted_proxy?(remote_address(conn)),
         [_ | _] = headers <- Plug.Conn.get_req_header(conn, "x-forwarded-for"),
         last when last != "" <-
           headers |> Enum.join(",") |> String.split(",") |> List.last() |> String.trim(),
         {:ok, ip} <- :inet.parse_strict_address(String.to_charlist(last)) do
      format_address(ip)
    else
      _ -> nil
    end
  end

  @doc """
  What limits count for an IP address: an IPv4 address itself, and for IPv6 its
  /64 network. A single connection usually has a whole /64, so a limit per IPv6
  address would be none.
  """
  @spec network(String.t()) :: String.t()
  def network(ip) do
    case :inet.parse_address(String.to_charlist(ip)) do
      {:ok, {a, b, c, d, _, _, _, _}} -> format_address({a, b, c, d, 0, 0, 0, 0}) <> "/64"
      _ -> ip
    end
  end

  @doc "Whether the address is one of `TRUSTED_PROXIES`, single or in a range."
  @spec trusted_proxy?(String.t()) :: boolean()
  def trusted_proxy?(address), do: Keila.InstanceKeys.Cidr.member?(address, trusted_proxies())

  @doc "The address of the other end of the connection."
  @spec remote_address(Plug.Conn.t()) :: String.t()
  def remote_address(conn), do: format_address(conn.remote_ip)

  # An IPv4 address that arrives in IPv6 form is the same address.
  defp format_address({0, 0, 0, 0, 0, 0xFFFF, high, low}),
    do: format_address({div(high, 256), rem(high, 256), div(low, 256), rem(low, 256)})

  defp format_address(ip), do: ip |> :inet.ntoa() |> to_string()

  defp subjects(conn, email) do
    account = if Keila.Demo.public_login?(email), do: [], else: [{:account, email}]

    case client_ip(conn) do
      nil -> account
      ip -> account ++ [{:ip, network(ip)}]
    end
  end

  defp notify_started(scope, email, results) do
    for {{kind, _} = subject, {:locked, until}} <- results do
      Logger.info(
        "Sign-in locked until #{DateTime.to_iso8601(until)} for #{kind} #{LoginThrottle.key(scope, subject)}"
      )

      if kind == :account, do: notify(scope, email, subject, until)
    end
  end

  defp locked_or(results, changeset) do
    case for({_subject, {:locked, until}} <- results, do: until) do
      [] ->
        {:error, changeset}

      untils ->
        {:locked,
         max(1, ceil(DateTime.diff(Enum.max(untils, DateTime), DateTime.utc_now()) / 60))}
    end
  end

  # Only for existing accounts, at most once an hour.
  defp notify(scope, email, subject, until) do
    with %Auth.User{} = user <- find_user(email),
         true <- LoginThrottle.claim_notice(scope, subject) do
      Keila.TwoFactor.NoticeWorker.enqueue(user.id, :sign_in_locked, %{
        "locked_until" => DateTime.to_iso8601(until)
      })
    end
  end

  defp find_user(email) do
    import Ecto.Query
    email = email |> String.trim() |> String.downcase()

    from(u in Auth.User, where: fragment("lower(?)", u.email) == ^email, limit: 1)
    |> Keila.Repo.one()
  end

  defp trusted_proxies() do
    Application.get_env(:keila, __MODULE__, [])
    |> Keyword.get(:trusted_proxies, ["127.0.0.1", "::1"])
  end
end
