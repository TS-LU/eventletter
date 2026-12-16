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
  # The sessions live in a cookie of 4096 bytes, so a browser keeps this many.
  @max_link_sessions 6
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
  two hours. Expired entries of other links are removed, and only the latest
  links are kept.
  """
  @spec put_link_session(Plug.Conn.t(), String.t(), struct()) :: Plug.Conn.t()
  def put_link_session(conn, key, participant) do
    conn
    |> make_room(key)
    |> put_session(key, %{
      "participant_id" => participant.id,
      "link_version" => participant.link_version,
      "expires_at" => System.system_time(:second) + @session_ttl
    })
  end

  # Leaves room for the entry under `key`.
  defp make_room(conn, key) do
    now = System.system_time(:second)

    others =
      for {other, %{"participant_id" => _, "expires_at" => expires_at}} <- get_session(conn),
          other != key,
          do: {other, expires_at}

    {valid, expired} = Enum.split_with(others, fn {_, expires_at} -> expires_at > now end)
    surplus = valid |> Enum.sort_by(&elem(&1, 1), :desc) |> Enum.drop(@max_link_sessions - 1)

    Enum.reduce(expired ++ surplus, conn, fn {other, _}, conn -> delete_session(conn, other) end)
  end

  @doc """
  Reads the participant stored under `key`. `fetch` loads a participant by
  id; it must still have the link version from the session and a contact.
  """
  @spec link_session_participant(Plug.Conn.t(), String.t(), (term() -> struct() | nil)) ::
          {:ok, struct()} | :error
  def link_session_participant(conn, key, fetch) do
    with %{"participant_id" => id, "link_version" => version, "expires_at" => expires_at} <-
           get_session(conn, key),
         true <- expires_at > System.system_time(:second),
         %{link_version: ^version} = participant <- fetch.(id),
         true <- active?(participant) do
      {:ok, participant}
    else
      _ -> :error
    end
  end

  @doc """
  Returns `true` if the participant still has a contact. When a contact is
  deleted, its participant rows stay for the counts, but links, pages, files
  and calendar files of that person no longer work.
  """
  @spec active?(struct()) :: boolean()
  def active?(%{contact_id: contact_id}), do: not is_nil(contact_id)
  def active?(_participant), do: false

  @form_salt "public form v1"

  @doc """
  Returns a signed token for the answer or reply form. It binds the form to
  the person the page was rendered for (participant id and link version)
  and, for polls, to the dates shown (`options`, a list of
  `[option_id, fingerprint]`).
  """
  @spec form_token(struct(), list()) :: String.t()
  def form_token(participant, options \\ []) do
    Phoenix.Token.sign(KeilaWeb.Endpoint, @form_salt, %{
      "p" => to_string(participant.id),
      "v" => participant.link_version,
      "o" => options
    })
  end

  @doc """
  Checks the token of a submitted form against the participant of the
  session. Returns `{:ok, options}` with the dates the form showed, or
  `{:error, :other_person}` if the form was rendered for someone else, for
  an older link version, or is missing or too old.
  """
  @spec verify_form_token(term(), struct()) :: {:ok, list()} | {:error, :other_person}
  def verify_form_token(token, participant) when is_binary(token) do
    id = to_string(participant.id)
    version = participant.link_version

    case Phoenix.Token.verify(KeilaWeb.Endpoint, @form_salt, token, max_age: @session_ttl) do
      {:ok, %{"p" => ^id, "v" => ^version, "o" => options}} when is_list(options) ->
        {:ok, options}

      _ ->
        {:error, :other_person}
    end
  end

  def verify_form_token(_token, _participant), do: {:error, :other_person}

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
