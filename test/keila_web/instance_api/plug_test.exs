defmodule KeilaWeb.InstanceApi.PlugTest do
  use KeilaWeb.ConnCase, async: false

  alias Keila.InstanceKeys
  alias Keila.InstanceKeys.RateWindow
  alias KeilaWeb.InstanceApi.Plug, as: Guard

  setup do
    set(enabled: true, rate_limit_per_minute: 60)
    RateWindow.reset()
    {:ok, token} = InstanceKeys.create(%{name: "Monitoring", rights: ["status"]})
    %{token: token, key: token.key}
  end

  defp set(config) do
    old = Application.get_env(:keila, InstanceKeys)
    Application.put_env(:keila, InstanceKeys, config)

    on_exit(fn ->
      if old,
        do: Application.put_env(:keila, InstanceKeys, old),
        else: Application.delete_env(:keila, InstanceKeys)
    end)
  end

  defp request(key, opts \\ []) do
    conn = Phoenix.ConnTest.build_conn(Keyword.get(opts, :method, :get), "/api/admin/v1/status")
    conn = %{conn | remote_ip: Keyword.get(opts, :from, {127, 0, 0, 1})}

    conn =
      Enum.reduce(Keyword.get(opts, :headers, []), conn, fn {name, value}, conn ->
        Plug.Conn.put_req_header(conn, name, value)
      end)

    conn =
      if key, do: Plug.Conn.put_req_header(conn, "authorization", "Bearer " <> key), else: conn

    Guard.call(conn, Keyword.get(opts, :right, "status"))
  end

  test "a key with the right passes and nothing is cached", %{key: key, token: token} do
    conn = request(key)

    refute conn.halted
    assert conn.assigns.instance_key.id == token.id
    assert Plug.Conn.get_resp_header(conn, "cache-control") == ["no-store"]
  end

  test "switched off, the paths are not found", %{key: key} do
    set(enabled: false)
    assert request(key).status == 404
  end

  test "without or with a wrong key: 401", %{key: key} do
    assert request(nil).status == 401
    assert request("eli_wrong").status == 401
    assert request(String.trim_leading(key, "eli_")).status == 401
  end

  test "a missing right: 403 with its name", %{key: key} do
    conn = request(key, right: "sending")

    assert conn.status == 403
    assert conn.resp_body =~ "missing_right:sending"
  end

  test "no preflight", %{key: key} do
    assert request(key, method: :options).status == 403
  end

  test "plain HTTP from another machine is refused", %{key: key} do
    assert request(key, from: {198, 51, 100, 1}).status == 400

    claimed = [{"x-forwarded-proto", "https"}]
    assert request(key, from: {198, 51, 100, 1}, headers: claimed).status == 400
  end

  test "behind a trusted proxy its header counts", %{key: key} do
    https = [{"x-forwarded-proto", "https"}, {"x-forwarded-for", "198.51.100.7"}]
    http = [{"x-forwarded-proto", "http"}, {"x-forwarded-for", "198.51.100.7"}]

    refute request(key, headers: https).halted
    assert request(key, headers: http).status == 400
    assert request(key, headers: [{"x-forwarded-for", "198.51.100.7"}]).status == 400
  end

  test "a large body is refused", %{key: key} do
    assert request(key, headers: [{"content-length", "4097"}]).status == 413
  end

  test "the limit per key", %{key: key} do
    set(enabled: true, rate_limit_per_minute: 2)

    refute request(key).halted
    refute request(key).halted
    conn = request(key)
    assert conn.status == 429
    assert [_] = Plug.Conn.get_resp_header(conn, "retry-after")
  end

  test "0 switches the limit off", %{key: key} do
    set(enabled: true, rate_limit_per_minute: 0)
    for _ <- 1..70, do: refute(request(key).halted)
  end

  test "20 wrong keys block the address, not others", %{key: key} do
    for _ <- 1..20, do: assert(request("eli_wrong").status == 401)

    assert request(key).status == 429

    other = [{"x-forwarded-proto", "https"}, {"x-forwarded-for", "198.51.100.7"}]
    refute request(key, headers: other).halted
  end

  test "wrong keys from one IPv6 network count together", %{key: key} do
    from = fn ip -> [{"x-forwarded-proto", "https"}, {"x-forwarded-for", ip}] end

    for n <- 1..20,
        do: assert(request("eli_wrong", headers: from.("2001:db8:0:1::#{n}")).status == 401)

    assert request(key, headers: from.("2001:db8:0:1:ffff::1")).status == 429
    refute request(key, headers: from.("2001:db8:0:2::1")).halted
  end

  test "an instance key opens no project interface", %{conn: conn, key: key} do
    conn =
      conn
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> key)
      |> Phoenix.ConnTest.dispatch(KeilaWeb.Endpoint, :get, "/api/v1/contacts")

    assert conn.status == 403
  end
end
