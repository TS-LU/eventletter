defmodule Keila.SafeFetch do
  @moduledoc """
  Fetches a file from an address that a stranger typed in (ADR 0038).

  - Only `https` on port 443 and only host names, never IP addresses.
  - The name is looked up once. All of its addresses have to be public, and the
    connection goes to exactly the addresses that were checked. The name is still
    used for the certificate.
  - Redirects are followed at most three times, or less often, and checked in the same way.
  - Time, size, memory and the number of fetches at once are limited.
  - Environment variables for proxies are not used.

  The body is never collected here. Each piece goes to `step` as it arrives, so
  the caller can drop what it doesn't need. `finish` turns the rest into the
  result. Both run in the process of the fetch, and only the result leaves it.

  Errors don't say why an address was not reachable: a private address looks the
  same as a server that doesn't answer. Neither the address nor the content is
  logged.
  """

  alias Keila.SafeFetch.PublicAddress

  @supervisor __MODULE__.TaskSupervisor
  @max_at_once 4

  @max_url_bytes 2048
  @max_redirects 3
  @connect_timeout 3_000
  @lookup_timeout 3_000
  @max_heap_words 16_000_000

  @redirects [301, 302, 303, 307, 308]
  @not_found [401, 403, 404, 410]

  # Names that only exist inside a network, and the reserved ones
  @private_names ~r/\.(local|localhost|internal|intranet|lan|home|corp|arpa|test|invalid|onion)\z/
  # At least two labels, the last one starting with a letter. That leaves out IP
  # addresses in every notation.
  @host_name ~r/\A([a-z0-9_]([a-z0-9_-]*[a-z0-9_])?\.)+[a-z][a-z0-9-]*\z/

  @type reason :: :bad_address | :unreachable | :not_found | :too_large | :busy | atom()
  @type step :: (binary(), acc :: term() -> {:cont, term()} | {:error, reason()})
  @type finish :: (acc :: term() -> {:ok, term()} | {:error, reason()})

  @doc false
  def child_spec(_opts) do
    Supervisor.child_spec({Task.Supervisor, name: @supervisor, max_children: @max_at_once},
      id: __MODULE__
    )
  end

  @doc """
  Fetches `url` and returns what `finish` makes of it.

  Options:
  - `:timeout` for the whole fetch in milliseconds (10 seconds)
  - `:finish_timeout` for `finish` in milliseconds (5 seconds)
  - `:max_bytes` (5 MB)
  - `:max_redirects` (3)
  - `:accept`, the content type to ask for (`text/calendar`)

  `:resolver`, `:public?`, `:port` and `:transport_opts` exist for tests only.
  They must never come from a setting: that would open the way into the network
  of the instance.
  """
  @spec get(String.t(), {acc :: term(), step(), finish()}, keyword()) ::
          {:ok, term()} | {:error, reason()}
  def get(url, {_acc, _step, _finish} = collector, opts \\ []) do
    opts = Keyword.merge(defaults(), opts)

    with {:ok, uri} <- check_url(url, :typed_in) do
      isolated(fn -> fetch(uri, collector, opts) end, opts[:timeout] + opts[:finish_timeout])
    end
  end

  defp defaults do
    [
      timeout: 10_000,
      finish_timeout: 5_000,
      max_bytes: 5_000_000,
      max_redirects: @max_redirects,
      accept: "text/calendar",
      resolver: &resolve/1,
      public?: &PublicAddress.public?/1,
      port: 443,
      transport_opts: []
    ]
  end

  # Runs `fun` in a process of its own that ends with the caller, after the
  # timeout or when it needs too much memory. Exceptions are swallowed, because
  # their messages and reports could contain the address or the content.
  defp isolated(fun, timeout) do
    caller = self()

    case start_task(fn -> guarded(fun, caller, timeout) end) do
      {:ok, task} ->
        case Task.yield(task, timeout + 500) || Task.shutdown(task, :brutal_kill) do
          {:ok, result} -> result
          _ -> {:error, :unreachable}
        end

      :error ->
        {:error, :busy}
    end
  end

  # `async_nolink/2` raises when all places are taken.
  defp start_task(fun) do
    {:ok, Task.Supervisor.async_nolink(@supervisor, fun)}
  rescue
    RuntimeError -> :error
  end

  defp guarded(fun, caller, timeout) do
    Process.flag(:max_heap_size, %{
      size: @max_heap_words,
      kill: true,
      error_logger: false,
      include_shared_binaries: true
    })

    worker = self()
    spawn(fn -> end_with(caller, worker, timeout) end)

    try do
      fun.()
    rescue
      _ -> {:error, :unreachable}
    catch
      _, _ -> {:error, :unreachable}
    end
  end

  defp end_with(caller, worker, timeout) do
    Process.monitor(caller)
    Process.monitor(worker)

    receive do
      {:DOWN, _, :process, _, _} -> :ok
    after
      timeout -> :ok
    end

    Process.exit(worker, :kill)
  end

  defp fetch(uri, {acc, step, finish}, opts) do
    deadline = now() + opts[:timeout]

    with {:ok, acc} <- follow(uri, {acc, step}, opts, deadline, opts[:max_redirects]) do
      finish.(acc)
    end
  end

  defp follow(uri, collector, opts, deadline, redirects_left) do
    with {:ok, addresses} <- checked_addresses(uri.host, opts) do
      case request(uri, addresses, collector, opts, deadline) do
        {:redirect, location} when redirects_left > 0 ->
          case uri |> URI.merge(location) |> to_string() |> check_url(:redirect) do
            {:ok, uri} -> follow(uri, collector, opts, deadline, redirects_left - 1)
            {:error, :bad_address} -> {:error, :unreachable}
          end

        {:redirect, _location} ->
          {:error, :unreachable}

        result ->
          result
      end
    end
  end

  defp check_url(url, source) when is_binary(url) and byte_size(url) <= @max_url_bytes do
    with {:ok, %URI{scheme: "https", userinfo: nil, port: 443, host: host} = uri}
         when is_binary(host) <- url |> normalize(source) |> URI.new(),
         host = String.downcase(host),
         true <- byte_size(host) <= 253,
         true <- host =~ @host_name,
         false <- host =~ @private_names do
      {:ok, %{uri | host: host, fragment: nil}}
    else
      _ -> {:error, :bad_address}
    end
  end

  defp check_url(_url, _source), do: {:error, :bad_address}

  # Calendars are often given as webcal://, which means the same address.
  defp normalize(url, :typed_in) do
    url |> String.trim() |> String.replace(~r/\Awebcals?:/i, "https:")
  end

  defp normalize(url, :redirect), do: url

  # One lookup only. A second one could give another answer than the checked one.
  defp checked_addresses(host, opts) do
    addresses = opts[:resolver].(host)

    if addresses != [] and Enum.all?(addresses, opts[:public?]) do
      {:ok, Enum.take(addresses, 3)}
    else
      {:error, :unreachable}
    end
  end

  defp resolve(host) do
    for family <- [:inet, :inet6],
        {:ok, addresses} <- [:inet.getaddrs(String.to_charlist(host), family, @lookup_timeout)],
        address <- addresses,
        uniq: true,
        do: address
  end

  defp request(_uri, [], _collector, _opts, _deadline), do: {:error, :unreachable}

  defp request(uri, [address | others], collector, opts, deadline) do
    connect_opts = [
      # For the certificate, SNI and the Host header. The connection itself goes
      # to the checked address.
      hostname: uri.host,
      protocols: [:http1],
      mode: :passive,
      transport_opts:
        [timeout: min(@connect_timeout, time_left(deadline)), log_level: :none] ++
          opts[:transport_opts]
    ]

    case Mint.HTTP.connect(:https, address, opts[:port], connect_opts) do
      {:ok, conn} -> send_request(conn, uri, collector, opts, deadline)
      {:error, _reason} -> request(uri, others, collector, opts, deadline)
    end
  end

  defp send_request(conn, uri, {acc, step}, opts, deadline) do
    path = (uri.path || "/") <> if(uri.query, do: "?" <> uri.query, else: "")

    headers = [
      {"user-agent", "EventLetter"},
      {"accept", opts[:accept]},
      # A small compressed answer could unpack to a huge one.
      {"accept-encoding", "identity"}
    ]

    case Mint.HTTP.request(conn, "GET", path, headers, nil) do
      {:ok, conn, _ref} ->
        state = %{status: nil, bytes: 0, acc: acc, step: step, max_bytes: opts[:max_bytes]}
        receive_response(conn, state, deadline)

      {:error, _conn, _reason} ->
        {:error, :unreachable}
    end
  end

  defp receive_response(conn, state, deadline) do
    case Mint.HTTP.recv(conn, 0, time_left(deadline)) do
      {:ok, conn, parts} ->
        case Enum.reduce_while(parts, state, &handle_part/2) do
          %{} = state ->
            receive_response(conn, state, deadline)

          result ->
            Mint.HTTP.close(conn)
            result
        end

      {:error, _conn, _reason, _parts} ->
        {:error, :unreachable}
    end
  end

  defp handle_part({:status, _ref, status}, state), do: {:cont, %{state | status: status}}

  defp handle_part({:headers, _ref, headers}, %{status: status} = state) do
    location = header(headers, "location")

    cond do
      status in @redirects and is_binary(location) -> {:halt, {:redirect, location}}
      status in @not_found -> {:halt, {:error, :not_found}}
      status != 200 -> {:halt, {:error, :unreachable}}
      compressed?(headers) -> {:halt, {:error, :unreachable}}
      true -> {:cont, state}
    end
  end

  defp handle_part({:data, _ref, data}, state) do
    bytes = state.bytes + byte_size(data)

    with true <- bytes <= state.max_bytes,
         {:cont, acc} <- state.step.(data, state.acc) do
      {:cont, %{state | bytes: bytes, acc: acc}}
    else
      false -> {:halt, {:error, :too_large}}
      {:error, reason} -> {:halt, {:error, reason}}
    end
  end

  defp handle_part({:done, _ref}, state), do: {:halt, {:ok, state.acc}}
  defp handle_part({:error, _ref, _reason}, _state), do: {:halt, {:error, :unreachable}}

  defp compressed?(headers), do: header(headers, "content-encoding") not in [nil, "", "identity"]

  defp header(headers, name) do
    Enum.find_value(headers, fn {key, value} -> if String.downcase(key) == name, do: value end)
  end

  defp time_left(deadline), do: max(deadline - now(), 1)
  defp now, do: System.monotonic_time(:millisecond)
end
