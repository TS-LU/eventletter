defmodule KeilaWeb.AllowedOriginsTest do
  use KeilaWeb.ConnCase, async: true

  alias KeilaWeb.AllowedOrigins

  # The check of Phoenix, with a handler per list because it caches the option
  defp allowed?(check_origin, origin) do
    handler = {__MODULE__, check_origin}

    conn =
      build_conn()
      |> Plug.Conn.put_req_header("origin", origin)
      |> Phoenix.Socket.Transport.check_origin(
        handler,
        KeilaWeb.Endpoint,
        [check_origin: check_origin],
        & &1
      )

    not conn.halted
  end

  test "without the variable the default stays" do
    assert AllowedOrigins.check_origin("events.example.org", nil) == nil
    assert AllowedOrigins.check_origin("events.example.org", "") == nil
    assert AllowedOrigins.check_origin("events.example.org", " , ") == nil
  end

  test "the host of URL_HOST and the listed origins are accepted, nothing else" do
    list =
      AllowedOrigins.check_origin(
        "events.example.org",
        "http://192.168.1.20:4000/, HTTPS://Box.example.ts.net, http://[fd7a::1]:4000"
      )

    assert allowed?(list, "https://events.example.org")
    assert allowed?(list, "http://192.168.1.20:4000")
    assert allowed?(list, "https://box.example.ts.net")
    assert allowed?(list, "http://[fd7a::1]:4000")

    refute allowed?(list, "http://192.168.1.20:5000")
    refute allowed?(list, "https://192.168.1.20:4000")
    refute allowed?(list, "http://box.example.ts.net")
    refute allowed?(list, "https://other.example.ts.net")
    refute allowed?(list, "https://events.example.org.attacker.test")
    refute allowed?(list, "null")
  end

  test "wildcards, paths and incomplete entries are refused" do
    for entry <- [
          "*",
          "//*",
          "https://*.ts.net",
          "192.168.1.20:4000",
          "box.example.ts.net",
          "//box.example.ts.net",
          "ftp://box.example.ts.net",
          "http://box.example.ts.net/app",
          "http://user@box.example.org",
          "http://box.example.ts.net?x=1",
          "http://"
        ] do
      assert_raise ArgumentError, ~r/URL_ADDITIONAL_ORIGINS/, fn ->
        AllowedOrigins.parse(entry)
      end
    end
  end

  describe "POST /live-origin" do
    defp ask(origin) do
      build_conn()
      |> Plug.Conn.put_req_header("origin", origin)
      |> post("/live-origin")
    end

    test "answers whether the live connection would be accepted" do
      host = KeilaWeb.Endpoint.config(:url)[:host]
      assert response(ask("http://#{host}:4000"), 204)

      ExUnit.CaptureLog.capture_log(fn ->
        assert response(ask("http://192.168.1.20:4000"), 403)
      end)
    end

    test "the notice is part of signed-in pages and hidden", %{conn: conn} do
      {_root, user} = with_seed()
      conn = conn |> with_login(user: user) |> get(Routes.account_path(conn, :edit))

      assert html_response(conn, 200) =~ ~r/<div id="live-origin-notice"[^>]*hidden/
    end
  end
end
