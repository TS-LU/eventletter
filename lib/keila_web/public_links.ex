defmodule KeilaWeb.PublicLinks do
  @moduledoc """
  Shared parts of the pages behind personal links (events and polls):
  privacy headers, short-lived sessions scoped to one record, and rate
  limits.

  ## Rate limits

  Behind a reverse proxy, `conn.remote_ip` is the proxy's address, so the
  limits do not count per IP address. Instead, callers count per person (from
  the link or the session) and all link requests together count against a
  global limit. The limits are configured under
  `config :keila, KeilaWeb.PublicEventController` with `:participant_limit`,
  `:global_limit` (requests) and `:window` (ms), and apply to events and
  polls alike.
  """
  import Plug.Conn

  @session_ttl 2 * 60 * 60
  @default_window 60_000
  @default_participant_limit 30
  @default_global_limit 1_000
  @global_bucket "event-public:global"

  @doc "Bucket shared by all requests to personal links."
  def global_bucket, do: @global_bucket

  @doc "Plug that keeps personal pages out of caches, referrers and search engines."
  def put_privacy_headers(conn, _opts) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("referrer-policy", "no-referrer")
    |> put_resp_header("x-robots-tag", "noindex, nofollow")
  end

  @doc """
  Stores the participant of a verified link in the session under `key` for
  two hours.
  """
  @spec put_link_session(Plug.Conn.t(), String.t(), struct()) :: Plug.Conn.t()
  def put_link_session(conn, key, participant) do
    put_session(conn, key, %{
      "participant_id" => participant.id,
      "link_version" => participant.link_version,
      "expires_at" => System.system_time(:second) + @session_ttl
    })
  end

  @doc """
  Reads the participant stored under `key`. `fetch` loads a participant by
  id; it must still have the link version from the session.
  """
  @spec link_session_participant(Plug.Conn.t(), String.t(), (term() -> struct() | nil)) ::
          {:ok, struct()} | :error
  def link_session_participant(conn, key, fetch) do
    with %{"participant_id" => id, "link_version" => version, "expires_at" => expires_at} <-
           get_session(conn, key),
         true <- expires_at > System.system_time(:second),
         %{link_version: ^version} = participant <- fetch.(id) do
      {:ok, participant}
    else
      _ -> :error
    end
  end

  @doc """
  Returns `true` if the request is within the global limit and, if
  `person_bucket` is given, within the limit for that person.
  """
  @spec within_limits?(String.t() | nil) :: boolean()
  def within_limits?(person_bucket) do
    config = Application.get_env(:keila, KeilaWeb.PublicEventController, [])
    window = Keyword.get(config, :window, @default_window)
    participant_limit = Keyword.get(config, :participant_limit, @default_participant_limit)
    global_limit = Keyword.get(config, :global_limit, @default_global_limit)

    buckets =
      [{@global_bucket, global_limit}] ++
        if(person_bucket, do: [{person_bucket, participant_limit}], else: [])

    Enum.all?(buckets, fn {bucket, limit} ->
      match?({:ok, _count}, ExRated.check_rate(bucket, window, limit))
    end)
  end
end
