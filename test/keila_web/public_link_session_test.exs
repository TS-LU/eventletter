defmodule KeilaWeb.PublicLinkSessionTest do
  @moduledoc """
  The sessions of personal links live in a cookie of 4096 bytes.
  """

  use ExUnit.Case, async: true
  import Plug.Conn

  alias KeilaWeb.PublicLinks

  @options Plug.Session.init(store: :cookie, key: "_keila_key", signing_salt: "test salt")

  defp blank do
    Plug.Test.conn(:get, "/")
    |> Map.put(:secret_key_base, String.duplicate("test-only-", 8))
    |> Plug.Session.call(@options)
    |> fetch_session()
  end

  defp key(number), do: "event-public:#{Ecto.UUID.cast!(<<number::128>>)}"

  defp open(conn, number),
    do: PublicLinks.put_link_session(conn, key(number), %{id: key(number), link_version: 1})

  test "many different links still fit into the cookie, the latest one among them" do
    conn =
      Enum.reduce(1..50, blank(), &open(&2, &1))
      |> put_session(:token, String.duplicate("a", 64))

    assert get_session(conn, key(50))
    assert send_resp(conn, 200, "ok").status == 200
  end

  test "opening the same link again keeps one entry" do
    conn = Enum.reduce(1..5, blank(), fn _, conn -> open(conn, 1) end)

    assert map_size(get_session(conn)) == 1
  end

  test "expired entries go, other parts of the session stay" do
    conn =
      blank()
      |> put_session(:token, "kept")
      |> put_session(key(1), %{
        "participant_id" => "old",
        "link_version" => 1,
        "expires_at" => System.system_time(:second) - 1
      })
      |> open(2)

    refute get_session(conn, key(1))
    assert get_session(conn, :token) == "kept"
  end
end
