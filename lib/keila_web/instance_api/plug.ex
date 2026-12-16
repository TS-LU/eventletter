defmodule KeilaWeb.InstanceApi.Plug do
  @moduledoc """
  Guards every request below `/api/admin/v1` (ADR 0036).

      plug KeilaWeb.InstanceApi.Plug, right: "status"

  Without `ADMIN_API_ENABLED` the paths answer 404. Otherwise a request needs
  HTTPS (or comes from the same machine), a valid key in the `Authorization`
  header with the given right, and stays below the limits. There is no CORS.
  The assigned `:instance_key` is the key of the request.
  """

  @behaviour Plug
  import Plug.Conn
  alias Keila.InstanceKeys
  alias Keila.InstanceKeys.RateWindow
  alias KeilaWeb.LoginBrake

  @max_body 4096
  @failures 20
  @failure_window 600

  @impl true
  def init(opts), do: Keyword.fetch!(opts, :right)

  @impl true
  def call(conn, right) do
    conn = put_resp_header(conn, "cache-control", "no-store")

    with :ok <- enabled(),
         :ok <- no_preflight(conn),
         :ok <- secure(conn),
         :ok <- small(conn),
         ip = address(conn),
         :ok <- not_blocked(ip),
         {:ok, token} <- authenticate(conn, ip),
         :ok <- allowed(token, right),
         :ok <- within_limit(token) do
      assign(conn, :instance_key, token)
    else
      {:error, status, code, headers} -> refuse(conn, status, code, headers)
    end
  end

  defp enabled() do
    if InstanceKeys.enabled?(), do: :ok, else: error(404, "not_found")
  end

  defp no_preflight(%{method: "OPTIONS"}), do: error(403, "no_cross_origin_requests")
  defp no_preflight(_conn), do: :ok

  # HTTPS, told by the server or by a trusted proxy, or a direct request from
  # the same machine.
  defp secure(conn) do
    remote = remote_address(conn)
    forwarded = get_req_header(conn, "x-forwarded-proto")

    secure? =
      cond do
        forwarded != [] and remote in trusted_proxies() -> List.last(forwarded) == "https"
        conn.scheme == :https -> true
        true -> loopback?(conn.remote_ip) and get_req_header(conn, "x-forwarded-for") == []
      end

    if secure?, do: :ok, else: error(400, "https_required")
  end

  defp small(conn) do
    with [length] <- get_req_header(conn, "content-length"),
         {length, ""} when length > @max_body <- Integer.parse(length) do
      error(413, "body_too_large")
    else
      _ -> :ok
    end
  end

  defp not_blocked(ip) do
    if RateWindow.count({:refused, ip}, @failure_window) >= @failures do
      too_many(@failure_window)
    else
      :ok
    end
  end

  defp authenticate(conn, ip) do
    with ["Bearer " <> key] <- get_req_header(conn, "authorization"),
         {:ok, token} <- InstanceKeys.authenticate(String.trim(key), ip) do
      {:ok, token}
    else
      _ ->
        RateWindow.hit({:refused, ip}, @failure_window)
        InstanceKeys.log_refused()
        error(401, "invalid_key", [{"www-authenticate", "Bearer"}])
    end
  end

  defp allowed(token, right) do
    if InstanceKeys.right?(token, right), do: :ok, else: error(403, "missing_right:#{right}")
  end

  defp within_limit(token) do
    limit = InstanceKeys.rate_limit_per_minute()

    if limit > 0 and RateWindow.hit({:key, token.id}, 60) > limit,
      do: too_many(60),
      else: :ok
  end

  defp too_many(window),
    do:
      error(429, "too_many_requests", [
        {"retry-after", to_string(RateWindow.retry_after(window))}
      ])

  defp error(status, code, headers \\ []), do: {:error, status, code, headers}

  defp refuse(conn, status, code, headers) do
    headers
    |> Enum.reduce(conn, fn {name, value}, conn -> put_resp_header(conn, name, value) end)
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(%{"errors" => [%{"code" => code}]}))
    |> halt()
  end

  # The visitor behind a trusted proxy, otherwise the other end of the connection.
  defp address(conn), do: LoginBrake.client_ip(conn) || remote_address(conn)

  defp remote_address(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()

  defp loopback?({127, _, _, _}), do: true
  defp loopback?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp loopback?({0, 0, 0, 0, 0, 0xFFFF, high, _}), do: div(high, 256) == 127
  defp loopback?(_), do: false

  defp trusted_proxies() do
    Application.get_env(:keila, LoginBrake, [])
    |> Keyword.get(:trusted_proxies, ["127.0.0.1", "::1"])
  end
end
