defmodule Keila.SafeFetchTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureLog

  alias Keila.SafeFetch
  alias Keila.SafeFetch.PublicAddress

  # Two servers with the same certificate. 127.0.0.2 stands for the internet,
  # 127.0.0.1 for the network of the instance.
  @outside {127, 0, 0, 2}
  @inside {127, 0, 0, 1}

  @names %{
    "cal.example.org" => [@outside],
    "other.example.org" => [@outside],
    "inside.example.org" => [@inside],
    "mixed.example.org" => [@outside, @inside],
    "wrong-certificate.example.org" => [@outside],
    "unknown.example.org" => []
  }
  # The certificate fits the refused names too. Otherwise the tests about them
  # would pass because of the certificate.
  @certified ~w(cal.example.org other.example.org inside.example.org mixed.example.org)

  defmodule Server do
    import Plug.Conn

    def init(opts), do: opts

    def call(conn, {side, state}) do
      request = {side, conn.host, conn.request_path, conn.req_headers}

      test =
        Agent.get_and_update(state, &{&1.test, %{&1 | requests: [request | &1.requests]}})

      respond(conn.path_info, conn, test)
    end

    defp respond(["ok"], conn, _), do: send_resp(conn, 200, "content")

    defp respond(["calendar"], conn, _) do
      send_resp(conn, 200, """
      BEGIN:VCALENDAR
      BEGIN:VEVENT
      SUMMARY:SECRET
      DTSTART:20270212T180000Z
      DTEND:20270212T190000Z
      END:VEVENT
      END:VCALENDAR
      """)
    end

    defp respond(["status", status], conn, _), do: send_resp(conn, String.to_integer(status), "")

    defp respond(["zipped"], conn, _) do
      conn
      |> put_resp_header("content-encoding", "gzip")
      |> send_resp(200, :zlib.gzip(:binary.copy("0", 50_000_000)))
    end

    defp respond(["big"], conn, _) do
      repeat(send_chunked(conn, 200), 200, fn -> :binary.copy("x", 100_000) end)
    end

    defp respond(["slow"], conn, _) do
      repeat(send_chunked(conn, 200), 50, fn ->
        Process.sleep(200)
        "x"
      end)
    end

    defp respond(["wait"], conn, test) do
      send(test, {:waiting, self()})

      receive do
        :go_on -> send_resp(conn, 200, "content")
      after
        10_000 -> conn
      end
    end

    defp respond(["to"], conn, _) do
      conn = fetch_query_params(conn)
      conn |> put_resp_header("location", conn.query_params["url"]) |> send_resp(302, "")
    end

    defp respond(_, conn, _), do: send_resp(conn, 404, "")

    defp repeat(conn, 0, _fun), do: conn

    defp repeat(conn, times, fun) do
      case chunk(conn, fun.()) do
        {:ok, conn} -> repeat(conn, times - 1, fun)
        {:error, _} -> conn
      end
    end
  end

  setup_all do
    state = start_supervised!({Agent, fn -> %{test: nil, requests: []} end})
    %{server_config: server, client_config: client} = certificates()

    start = fn side, ip, port ->
      start_supervised!(
        {Bandit,
         plug: {Server, {side, state}},
         ip: ip,
         port: port,
         scheme: :https,
         startup_log: false,
         thousand_island_options: [
           num_acceptors: 5,
           shutdown_timeout: 100,
           transport_options: [log_level: :none] ++ Keyword.take(server, [:cert, :key, :cacerts])
         ]},
        id: side
      )
    end

    {:ok, {_, port}} = :outside |> start.(@outside, 0) |> ThousandIsland.listener_info()
    start.(:inside, @inside, port)

    %{state: state, port: port, cacerts: client[:cacerts]}
  end

  setup %{state: state} do
    test = self()
    Agent.update(state, fn _ -> %{test: test, requests: []} end)
  end

  # Made for this run only, so that no key lies in the repository.
  defp certificates do
    names = {:Extension, {2, 5, 29, 17}, false, for(n <- @certified, do: {:dNSName, ~c"#{n}"})}
    options = [key: {:namedCurve, :secp256r1}, digest: :sha256]
    chain = %{root: options, intermediates: [], peer: options}

    :public_key.pkix_test_data(%{
      server_chain: %{chain | peer: [extensions: [names]] ++ options},
      client_chain: chain
    })
  end

  defp get(url, context, opts \\ []) do
    {collector, opts} = Keyword.pop(opts, :collector, collect())
    SafeFetch.get(url, collector, Keyword.merge(options(context), opts))
  end

  defp options(context) do
    [
      port: context.port,
      timeout: 3_000,
      transport_opts: [cacerts: context.cacerts],
      resolver: &Map.get(@names, &1, []),
      public?: &(&1 == @outside or PublicAddress.public?(&1))
    ]
  end

  defp collect, do: {"", &{:cont, &2 <> &1}, &{:ok, &1}}
  defp requests(context), do: context.state |> Agent.get(& &1.requests) |> Enum.reverse()
  defp to(url), do: "https://cal.example.org/to?" <> URI.encode_query(url: url)

  # Another answer for each lookup
  defp changing_answers(answers) do
    {:ok, agent} = Agent.start_link(fn -> {0, answers} end)

    resolver = fn _host ->
      Agent.get_and_update(agent, fn {count, [answer | rest]} ->
        {answer, {count + 1, if(rest == [], do: [answer], else: rest)}}
      end)
    end

    {resolver, fn -> Agent.get(agent, &elem(&1, 0)) end}
  end

  test "fetches a file and says nothing about the instance or the person", context do
    assert {:ok, "content"} = get(" webcal://CAL.example.org/ok ", context)
    assert [{:outside, "cal.example.org", "/ok", headers}] = requests(context)

    assert headers |> Enum.map(&elem(&1, 0)) |> Enum.sort() ==
             ~w(accept accept-encoding host user-agent)

    assert {"user-agent", "EventLetter"} in headers
  end

  test "follows no redirect and asks for another type if told so", context do
    url = to("https://cal.example.org/ok")
    assert {:ok, "content"} = get(url, context)
    assert {:error, :unreachable} = get(url, context, max_redirects: 0)

    assert {:ok, "content"} =
             get("https://cal.example.org/ok", context, accept: "application/json")

    assert {_, _, _, headers} = context |> requests() |> List.last()
    assert {"accept", "application/json"} in headers
  end

  test "hands over each piece and returns only the result", context do
    collector = {0, &{:cont, &2 + byte_size(&1)}, &{:ok, {:bytes, &1}}}
    assert {:ok, {:bytes, 7}} = get("https://cal.example.org/ok", context, collector: collector)

    stop = {0, fn _, _ -> {:error, :not_a_calendar} end, &{:ok, &1}}
    assert {:error, :not_a_calendar} = get("https://cal.example.org/ok", context, collector: stop)
  end

  for url <- [
        "",
        "http://cal.example.org/",
        "http://cal.example.org:443/",
        "ftp://cal.example.org/",
        "file:///etc/passwd",
        "//cal.example.org/",
        "https://cal.example.org:8443/",
        "https://cal.example.org:80/",
        "https://user:pw@cal.example.org/",
        "https://127.0.0.1/",
        "https://127.1/",
        "https://2130706433/",
        "https://0x7f.0.0.1/",
        "https://0177.0.0.1/",
        "https://[::1]/",
        "https://[::ffff:10.0.0.1]/",
        "https://localhost/",
        "https://a.localhost/",
        "https://db.internal/",
        "https://nas.local/",
        "https://postgres/",
        "https://cal.example.org./",
        "https://cal.example.org\\@10.0.0.1/",
        "https://cal.example.org/\r\nX: y",
        "https://ｃal.example.org/",
        "https://127。0。0。1/"
      ] do
    test "refuses #{inspect(url)} without a lookup" do
      test = self()

      resolver = fn _ ->
        send(test, :lookup)
        []
      end

      assert {:error, :bad_address} = SafeFetch.get(unquote(url), collect(), resolver: resolver)
      refute_received :lookup
    end
  end

  test "refuses a very long address and anything but text" do
    long = "https://cal.example.org/" <> String.duplicate("a", 2048)
    assert {:error, :bad_address} = SafeFetch.get(long, collect())
    assert {:error, :bad_address} = SafeFetch.get(nil, collect())
    assert {:error, :bad_address} = SafeFetch.get(%{"a" => "b"}, collect())
  end

  test "never contacts a private address, also when only one of several is", context do
    assert {:error, :unreachable} = get("https://inside.example.org/ok", context)
    assert {:error, :unreachable} = get("https://mixed.example.org/ok", context)
    assert requests(context) == []
  end

  test "a private address looks like an unknown name", context do
    assert get("https://inside.example.org/ok", context) ==
             get("https://unknown.example.org/ok", context)
  end

  test "connects to the address it has checked, whatever the next lookup says", context do
    {resolver, lookups} = changing_answers([[@outside], [@inside]])
    assert {:ok, _} = get("https://cal.example.org/ok", context, resolver: resolver)
    assert lookups.() == 1
    assert [{:outside, _, _, _}] = requests(context)
  end

  test "checks the address again after a redirect", context do
    {resolver, _} = changing_answers([[@outside], [@inside]])
    assert {:error, :unreachable} = get(to("/ok"), context, resolver: resolver)
    assert [{:outside, _, "/to", _}] = requests(context)
  end

  test "follows redirects to other names and paths", context do
    assert {:ok, "content"} = get(to("https://other.example.org/ok"), context)
    assert {:ok, "content"} = get(to("/ok"), context)
  end

  for target <- [
        "https://10.0.0.5/x",
        "http://169.254.169.254/latest/meta-data/",
        "https://inside.example.org/ok",
        "http://cal.example.org/ok",
        "http://cal.example.org:443/ok",
        "https://cal.example.org:8443/ok",
        "https://a:b@cal.example.org/ok",
        "webcal://cal.example.org/ok",
        "file:///etc/passwd"
      ] do
    test "doesn't follow a redirect to #{target}", context do
      assert {:error, :unreachable} = get(to(unquote(target)), context)
      assert [{:outside, _, "/to", _}] = requests(context)
    end
  end

  test "stops after three redirects", context do
    chain = fn times ->
      Enum.reduce(1..times, "https://cal.example.org/ok", fn _, url -> to(url) end)
    end

    assert {:ok, _} = get(chain.(3), context)
    assert {:error, :unreachable} = get(chain.(4), context)
  end

  test "the certificate has to fit the name and come from a known authority", context do
    assert {:error, :unreachable} = get("https://wrong-certificate.example.org/ok", context)
    assert {:error, :unreachable} = get("https://cal.example.org/ok", context, transport_opts: [])
    assert requests(context) == []
  end

  test "tells a missing file from other answers", context do
    for status <- [401, 403, 404, 410] do
      assert {:error, :not_found} = get("https://cal.example.org/status/#{status}", context)
    end

    for status <- [204, 304, 429, 500] do
      assert {:error, :unreachable} = get("https://cal.example.org/status/#{status}", context)
    end
  end

  test "stops at the size limit and takes no compressed answer", context do
    url = "https://cal.example.org/big"
    assert {:error, :too_large} = get(url, context, max_bytes: 1_000_000)
    assert {:error, :unreachable} = get("https://cal.example.org/zipped", context)
  end

  test "stops at the time limit, also when data keeps coming", context do
    for path <- ["slow", "wait"] do
      url = "https://cal.example.org/#{path}"
      opts = [timeout: 500, finish_timeout: 200]
      {time, result} = :timer.tc(fn -> get(url, context, opts) end, :millisecond)
      assert result == {:error, :unreachable}
      assert time < 1_500
    end
  end

  # The privacy notice of the calendar comparison names this time.
  test "with the limits of production, fetch and result end after about 15 seconds", context do
    opts = context |> options() |> Keyword.delete(:timeout)
    endless = {"", &{:cont, &2 <> &1}, fn _ -> Process.sleep(:infinity) end}
    url = "https://cal.example.org/ok"

    {time, result} = :timer.tc(fn -> SafeFetch.get(url, endless, opts) end, :millisecond)

    assert result == {:error, :unreachable}
    assert_in_delta time, 15_000, 1_000
    assert_idle()
  end

  test "stops when the result takes too long or too much memory", context do
    url = "https://cal.example.org/ok"
    opts = [timeout: 500, finish_timeout: 200]
    endless = {"", &{:cont, &2 <> &1}, fn _ -> Process.sleep(:infinity) end}
    assert {:error, :unreachable} = get(url, context, [collector: endless] ++ opts)

    huge = {"", &{:cont, &2 <> &1}, fn _ -> {:ok, Enum.sum(Enum.to_list(1..50_000_000))} end}
    assert {:error, :unreachable} = get(url, context, collector: huge)
  end

  test "compares a poll with a calendar and gets nothing but the result", context do
    option = %Keila.Polls.Option{id: "a", starts_at: ~U[2027-02-12 18:00:00Z]}
    poll = %Keila.Polls.Poll{time_zone: "Europe/Luxembourg", options: [option]}
    fetch = &Keila.Polls.BusyTimes.fetch("https://cal.example.org/" <> &1, poll, options(context))

    assert fetch.("calendar") == {:ok, %{options: %{"a" => :busy}, empty?: false}}
    assert fetch.("ok") == {:error, :not_a_calendar}
  end

  test "only four fetches run at once", context do
    fetches =
      for _ <- 1..4, do: Task.async(fn -> get("https://cal.example.org/wait", context) end)

    servers =
      for _ <- 1..4 do
        assert_receive {:waiting, server}, 2_000
        server
      end

    assert {:error, :busy} = get("https://cal.example.org/ok", context)

    Enum.each(servers, &send(&1, :go_on))
    assert Enum.map(fetches, &Task.await/1) == List.duplicate({:ok, "content"}, 4)
    assert_idle()
    assert {:ok, _} = get("https://cal.example.org/ok", context)
  end

  test "a fetch ends with the process that asked for it", context do
    caller = spawn(fn -> get("https://cal.example.org/wait", context) end)
    assert_receive {:waiting, _}, 2_000
    assert [_] = running()
    Process.exit(caller, :kill)
    assert_idle()
  end

  test "ignores a proxy from the environment", context do
    names = ~w(HTTPS_PROXY https_proxy ALL_PROXY)
    before = Map.new(names, &{&1, System.get_env(&1)})
    on_exit(fn -> System.put_env(before) end)
    System.put_env(Map.new(names, &{&1, "http://127.0.0.1:9"}))
    assert {:ok, _} = get("https://cal.example.org/ok", context)
  end

  test "the address and the content don't reach the log", context do
    level = Logger.level()
    on_exit(fn -> Logger.configure(level: level) end)
    Logger.configure(level: :debug)

    log =
      capture_log(fn ->
        for host <- ["cal", "wrong-certificate", "unknown", "inside"],
            do: get("https://#{host}.example.org/SECRET", context)

        get("https://x\\SECRET", context)
        url = "https://cal.example.org/ok?SECRET"
        get(url, context, resolver: fn _ -> raise "SECRET" end)
        get(url, context, resolver: fn _ -> exit("SECRET") end)
        get(url, context, collector: {"", fn _, _ -> :erlang.error({:SECRET, 1}) end, & &1})

        get(url, context,
          collector: {"", &{:cont, &2 <> &1}, fn _ -> Process.exit(self(), :kill) end}
        )
      end)

    refute log =~ "SECRET"
    refute log =~ "example.org"
  end

  defp running, do: Task.Supervisor.children(SafeFetch.TaskSupervisor)

  defp assert_idle(attempts \\ 50) do
    cond do
      running() == [] -> :ok
      attempts == 0 -> flunk("a fetch is still running")
      true -> Process.sleep(20) && assert_idle(attempts - 1)
    end
  end
end
