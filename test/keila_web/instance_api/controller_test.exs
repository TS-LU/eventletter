defmodule KeilaWeb.InstanceApi.ControllerTest do
  use KeilaWeb.ConnCase, async: false

  alias Keila.{InstanceKeys, Operations.Cache, Operations.Health}

  setup %{conn: conn} do
    set(InstanceKeys, enabled: true, rate_limit_per_minute: 60)
    Keila.InstanceKeys.RateWindow.reset()
    Cache.clear(Keila.Operations.HealthCache)
    Cache.clear(Keila.Operations.StatusCache)
    Cache.clear(Keila.Operations.MetricsCache)
    {:ok, token} = InstanceKeys.create(%{name: "Monitoring", rights: ["status", "metrics"]})
    authorized = Plug.Conn.put_req_header(conn, "authorization", "Bearer " <> token.key)
    %{conn: conn, authorized: authorized}
  end

  defp set(module, config) do
    old = Application.get_env(:keila, module)
    Application.put_env(:keila, module, config)

    on_exit(fn ->
      if old,
        do: Application.put_env(:keila, module, old),
        else: Application.delete_env(:keila, module)
    end)
  end

  test "health needs no key and says yes or no only", %{conn: conn} do
    assert json_response(get(conn, "/health/live"), 200) == %{"status" => "ok"}
    assert json_response(get(conn, "/health/ready"), 200) == %{"status" => "ready"}
  end

  test "not ready while a migration is open", %{conn: conn} do
    [[latest]] = Keila.Repo.query!("SELECT max(version) FROM schema_migrations").rows
    Keila.Repo.query!("DELETE FROM schema_migrations WHERE version = $1", [latest])

    assert json_response(get(conn, "/health/ready"), 503) == %{"status" => "not_ready"}
  end

  test "HEALTH_ENDPOINTS limits them", %{conn: conn} do
    set(Health, endpoints: :live)
    assert get(conn, "/health/live").status == 200
    assert get(conn, "/health/ready").status == 404

    set(Health, endpoints: :off)
    assert get(conn, "/health/live").status == 404
  end

  test "status and numbers with a key", %{authorized: conn} do
    status = json_response(get(conn, "/api/admin/v1/status"), 200)["data"]
    assert status["version"] == Keila.Instance.current_version()

    metrics = json_response(get(conn, "/api/admin/v1/metrics"), 200)["data"]
    assert is_integer(metrics["projects"])
    refute Map.has_key?(metrics, "by_project")

    metrics = json_response(get(conn, "/api/admin/v1/metrics?by=project"), 200)["data"]
    assert is_list(metrics["by_project"])
  end

  test "numbers in the Prometheus format", %{authorized: conn} do
    conn = get(conn, "/api/admin/v1/metrics?format=prometheus")
    body = response(conn, 200)

    assert [type] = Plug.Conn.get_resp_header(conn, "content-type")
    assert type =~ "text/plain"

    for line <- String.split(body, "\n", trim: true), not String.starts_with?(line, "#") do
      assert line =~
               ~r/^eventletter_[a-z0-9_]+(\{[a-z0-9_]+="[^"]*"(,[a-z0-9_]+="[^"]*")*\})? \d+$/
    end
  end

  test "without a key or switched off", %{conn: conn, authorized: authorized} do
    assert get(conn, "/api/admin/v1/status").status == 401
    assert options(conn, "/api/admin/v1/status").status == 403

    set(InstanceKeys, enabled: false)
    assert get(authorized, "/api/admin/v1/status").status == 404
    assert get(conn, "/api/admin/v1/openapi").status == 404
  end

  test "the description of the interface", %{conn: conn} do
    spec = json_response(get(conn, "/api/admin/v1/openapi"), 200)
    assert Map.has_key?(spec["paths"], "/api/admin/v1/status")
  end
end
