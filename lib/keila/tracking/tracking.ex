defmodule Keila.Tracking do
  @moduledoc """
  Module for handling and tracking events.
  """

  use Keila.Repo
  alias __MODULE__.{Link, Click, Event}
  alias Keila.Mailings.{Campaign, Message}
  alias KeilaWeb.Router.Helpers, as: Routes

  @doc """
  Registers a new `Link` with given `url` for `Campaign` specified by
  `campaign_id`.
  """
  @spec register_link(String.t(), Campaign.id()) :: Link.t()
  def register_link(url, campaign_id) do
    Link.changeset(%{url: url, campaign_id: campaign_id})
    |> Repo.insert_or_update!(on_conflict: :nothing, conflict_target: [:url, :campaign_id])
    |> case do
      %{id: nil} -> find_link_by_url(url, campaign_id)
      link -> link
    end
  end

  @doc """
  Retrieves existing `Link` with given `url` from `Campaign` specified by
  `campaign_id`. If it doesn’t yet exist, creates and returns new `Link`.
  """
  @spec get_or_register_link(String.t(), Campaign.id()) :: Link.t()
  def get_or_register_link(url, campaign_id) do
    case find_link_by_url(url, campaign_id) do
      nil -> register_link(url, campaign_id)
      link -> link
    end
  end

  @doc """
  Retrieves existing `Link` with given `id`.
  """
  @spec get_link(Link.id()) :: Link.t() | nil
  def get_link(id) do
    Repo.get(Link, id)
  end

  @doc """
  Retrieves `Link` with given `url` from `Campaign` specified by `campaign_id`.
  """
  @spec find_link_by_url(String.t(), Campaign.id()) :: Link.t() | nil
  def find_link_by_url(url, campaign_id) do
    from(l in Link, where: l.url == ^url and l.campaign_id == ^campaign_id)
    |> Repo.one()
  end

  @doc """
  Returns URL for given parameters.

  ## `:click` URLs
  Returns hmac-signed URL for tracking `click` events and registers a `Link`.

  ## `:open` URLs
  Returns hmac-signed URL for tracking `:open` events without registering a
  `Link`.
  """
  def get_tracking_url(conn, :click, %{
        campaign_id: campaign_id,
        message_id: message_id,
        url: url
      }) do
    {encoded_url, link_id, hmac} = tracking_path_params(:click, campaign_id, message_id, url)

    Routes.tracking_url(conn, :track_click, encoded_url, message_id, link_id, hmac)
  end

  def get_tracking_url(conn, :open, %{
        campaign_id: campaign_id,
        message_id: message_id,
        url: url
      }) do
    {encoded_url, hmac} = tracking_path_params(:open, campaign_id, message_id, url)

    Routes.tracking_url(conn, :track_open, encoded_url, message_id, hmac)
  end

  @doc """
  Returns paths for given parameters.

  ## `:click` paths
  Returns hmac-signed path for tracking `click` events and registers a `Link`.

  ## `:open` paths
  Returns hmac-signed path for tracking `:open` events without registering a
  `Link`.
  """
  def get_tracking_path(conn, :click, %{
        campaign_id: campaign_id,
        message_id: message_id,
        url: url
      }) do
    {encoded_url, link_id, hmac} = tracking_path_params(:click, campaign_id, message_id, url)

    Routes.tracking_path(conn, :track_click, encoded_url, message_id, link_id, hmac)
  end

  def get_tracking_path(conn, :open, %{
        campaign_id: campaign_id,
        message_id: message_id,
        url: url
      }) do
    {encoded_url, hmac} = tracking_path_params(:open, campaign_id, message_id, url)

    Routes.tracking_path(conn, :track_open, encoded_url, message_id, hmac)
  end

  defp tracking_path_params(:click, campaign_id, message_id, url) do
    encoded_url = URI.encode_www_form(url)
    %Link{id: link_id} = get_or_register_link(url, campaign_id)
    hmac = create_hmac(encoded_url, message_id, link_id)

    {encoded_url, link_id, hmac}
  end

  defp tracking_path_params(:open, _campaign_id, message_id, url) do
    encoded_url = URI.encode_www_form(url)
    hmac = create_hmac(encoded_url, message_id)

    {encoded_url, hmac}
  end

  # Eventletter: the links of mails that were sent before measuring was switched
  # off still lead to their target, but nothing is recorded any more.
  @doc """
  Returns the URL behind a link with a message ID.
  """
  @spec track_click_and_get_link(String.t(), Message.id(), Link.id(), String.t()) ::
          {:ok, url :: String.t()} | :error
  def track_click_and_get_link(encoded_url, message_id, link_id, hmac) do
    if valid_hmac?(hmac, encoded_url, message_id, link_id),
      do: {:ok, URI.decode_www_form(encoded_url)},
      else: :error
  end

  @doc """
  Returns the URL behind an image of an email.
  """
  @spec track_open_and_get_link(String.t(), Message.id(), String.t()) ::
          {:ok, url :: String.t()} | :error
  def track_open_and_get_link(encoded_url, message_id, hmac) do
    if valid_hmac?(hmac, encoded_url, message_id),
      do: {:ok, URI.decode_www_form(encoded_url)},
      else: :error
  end

  defp valid_hmac?(hmac, encoded_url, message_id, link_id \\ nil) do
    Plug.Crypto.secure_compare(create_hmac(encoded_url, message_id, link_id), hmac)
  end

  @spec log_event(type :: String.t() | atom(), Contact.id(), Message.id() | nil, map()) ::
          {:ok, Event.t()}
  def log_event(type, contact_id, message_id \\ nil, data) do
    %{type: type, contact_id: contact_id, message_id: message_id, data: data}
    |> Event.changeset()
    |> Repo.insert()
  end

  @doc """
  Returns list of all Events for given `contact_id`.
  Events are sorted from latest to oldest.
  """
  @spec get_contact_events(Contact.id()) :: [Event.t()]
  def get_contact_events(contact_id) do
    from(e in Event,
      where: e.contact_id == ^contact_id,
      order_by: [desc: e.inserted_at],
      preload: [message: :campaign]
    )
    |> Repo.all()
  end

  @doc """
  Retrieves statistics about links for a `Campaign` specified by `campaign_id`.

  With `static`, links whose address is not in that list are added up into one
  entry without address, before the list is cut off (Eventletter).
  """
  def get_link_stats(campaign_id, static \\ nil) do
    # Eventletter: clicks of counting links are numbers per day
    clicks =
      from(c in Click, group_by: c.link_id, select: %{link_id: c.link_id, n: count()})

    counted =
      from(k in Keila.Tracking.LinkCount,
        group_by: k.link_id,
        select: %{link_id: k.link_id, n: sum(k.count)}
      )

    from(l in Link, where: l.campaign_id == ^campaign_id)
    |> join(:left, [l], c in subquery(clicks), on: c.link_id == l.id)
    |> join(:left, [l, _c], k in subquery(counted), on: k.link_id == l.id)
    |> select_link_clicks(static)
    |> subquery()
    |> group_by([s], s.url)
    |> order_by([s], desc: sum(s.n), asc: s.url)
    |> select([s], {s.url, type(sum(s.n), :integer)})
    |> limit(20)
    |> Repo.all()
  end

  defp select_link_clicks(query, nil),
    do: select(query, [l, c, k], %{url: l.url, n: coalesce(c.n, 0) + coalesce(k.n, 0)})

  # Eventletter: one address for all targets filled in per recipient
  defp select_link_clicks(query, static) do
    select(query, [l, c, k], %{
      url: fragment("CASE WHEN ? THEN ? END", l.url in ^static, l.url),
      n: coalesce(c.n, 0) + coalesce(k.n, 0)
    })
  end

  @doc "All clicks on the links of a campaign, also beyond the listed ones (Eventletter)."
  @spec get_click_total(Keila.Mailings.Campaign.id()) :: non_neg_integer()
  def get_click_total(campaign_id) do
    clicks =
      from(c in Click,
        join: l in assoc(c, :link),
        where: l.campaign_id == ^campaign_id
      )
      |> Repo.aggregate(:count)

    counted =
      from(k in Keila.Tracking.LinkCount, where: k.campaign_id == ^campaign_id)
      |> Repo.aggregate(:sum, :count)

    clicks + (counted || 0)
  end

  defp create_hmac(encoded_url, message_id, link_id \\ nil) do
    key = Application.get_env(:keila, KeilaWeb.Endpoint) |> Keyword.fetch!(:secret_key_base)
    message = :erlang.term_to_binary({encoded_url, message_id, link_id})

    :crypto.mac(:hmac, :sha256, key, message)
    |> Base.url_encode64(padding: false)
  end

  @bot_user_agents [
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/42.0.2311.135 Safari/537.36 Edge/12.246 Mozilla/5.0",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/104.0.0.0 Safari/537.36"
  ]
  defp is_bot?(user_agent) do
    user_agent in @bot_user_agents
  end

  # Eventletter: for the counting links
  @doc false
  def bot?(user_agent), do: is_bot?(user_agent)
end
