defmodule KeilaWeb.AuthSession.LifetimeTest do
  use KeilaWeb.ConnCase
  alias Keila.{Auth, Repo}
  alias KeilaWeb.AuthSession
  alias KeilaWeb.AuthSession.Lifetime

  @day 24 * 60 * 60
  @now ~U[2026-12-01 12:00:00Z]

  @session_opts Plug.Session.init(
                  store: :cookie,
                  key: "_keila_key",
                  signing_salt: "foo-salt"
                )

  setup do
    {_root, user} = with_seed()
    on_exit(fn -> Application.delete_env(:keila, Lifetime) end)
    %{user: user}
  end

  defp session_token(user, remember?, now \\ @now) do
    attrs = Lifetime.token_attrs(remember?, now)
    {:ok, token} = Auth.create_token(Map.merge(attrs, %{scope: "web.session", user_id: user.id}))
    token
  end

  defp stored_expiry(token), do: Repo.get!(Auth.Token, token.id).expires_at

  describe "token_attrs/2" do
    @tag :auth_session
    test "lasts one day without the box" do
      assert %{expires_at: expires_at, data: %{"remember" => false}} =
               Lifetime.token_attrs(false, @now)

      assert DateTime.diff(expires_at, @now) == @day
    end

    @tag :auth_session
    test "lasts SESSION_DAYS with the box, never past SESSION_MAX_DAYS" do
      assert %{expires_at: expires_at, data: data} = Lifetime.token_attrs(true, @now)
      assert DateTime.diff(expires_at, @now) == 14 * @day
      assert data["max_until"] == DateTime.to_unix(@now) + 30 * @day

      Application.put_env(:keila, Lifetime, days: 40, max_days: 60)
      assert %{expires_at: expires_at, data: data} = Lifetime.token_attrs(true, @now)
      assert DateTime.diff(expires_at, @now) == 30 * @day
      assert data["max_until"] == DateTime.to_unix(@now) + 30 * @day
    end
  end

  describe "extend/2" do
    @tag :auth_session
    test "leaves the token alone in the first half of the window", %{user: user} do
      token = session_token(user, true)
      later = DateTime.add(@now, 6 * @day)

      assert Lifetime.extend(token, later).expires_at == token.expires_at
      assert stored_expiry(token) == token.expires_at
    end

    @tag :auth_session
    test "moves the expiry by a full window in the second half", %{user: user} do
      token = session_token(user, true)
      later = DateTime.add(@now, 8 * @day)

      extended = Lifetime.extend(token, later)
      assert DateTime.diff(extended.expires_at, later) == 14 * @day
      assert stored_expiry(token) == extended.expires_at
    end

    @tag :auth_session
    test "one day without the box", %{user: user} do
      token = session_token(user, false)
      later = DateTime.add(@now, 13 * 60 * 60)

      extended = Lifetime.extend(token, later)
      assert DateTime.diff(extended.expires_at, later) == @day
    end

    @tag :auth_session
    test "stops at SESSION_MAX_DAYS after sign-in", %{user: user} do
      token = session_token(user, true)
      later = DateTime.add(@now, 25 * @day)
      token = %{token | expires_at: DateTime.add(@now, 28 * @day)}

      extended = Lifetime.extend(token, later)
      assert extended.expires_at == DateTime.add(@now, 30 * @day)

      # At the limit there is nothing left to extend
      last = DateTime.add(@now, 29 * @day)
      assert Lifetime.extend(extended, last).expires_at == extended.expires_at
    end

    @tag :auth_session
    test "does not write for a step shorter than an hour", %{user: user} do
      token = session_token(user, true)
      max_until = DateTime.add(@now, 30 * @day)
      token = %{token | expires_at: DateTime.add(max_until, -30 * 60)}
      later = DateTime.add(max_until, -@day)

      assert Lifetime.extend(token, later) == token
    end

    @tag :auth_session
    test "an old token without data ends SESSION_MAX_DAYS after it was made", %{user: user} do
      {:ok, token} = Auth.create_token(%{scope: "web.session", user_id: user.id})
      later = DateTime.add(token.inserted_at, 29 * @day + 23 * 60 * 60)
      token = %{token | expires_at: DateTime.add(later, 60 * 60)}

      extended = Lifetime.extend(token, later)
      assert extended.expires_at == DateTime.add(token.inserted_at, 30 * @day)
    end
  end

  describe "sign-in and expiry" do
    defp init_session(conn) do
      conn
      |> Map.put(:secret_key_base, :crypto.strong_rand_bytes(64))
      |> Plug.Session.call(@session_opts)
      |> fetch_session()
    end

    @tag :auth_session
    test "the plug extends the session token", %{conn: conn, user: user} do
      conn =
        conn
        |> init_session()
        |> AuthSession.start_auth_session(user.id, remember: true)

      key = get_session(conn, :token)
      token = Auth.find_token(key, "web.session")
      assert Lifetime.remember?(token)

      # Let the token run into the second half of its window
      soon = DateTime.utc_now() |> DateTime.add(2 * @day) |> DateTime.truncate(:second)
      Repo.update_all(Auth.Token, set: [expires_at: soon])

      conn = AuthSession.Plug.call(conn, [])
      assert conn.assigns.current_user.id == user.id
      assert DateTime.diff(Auth.find_token(key, "web.session").expires_at, soon) > 10 * @day
    end

    @tag :auth_session
    test "an expired session sends to the sign-in page with a notice", %{
      conn: conn,
      user: user
    } do
      conn = with_login(conn, user: user)
      Repo.update_all(Auth.Token, set: [expires_at: ~U[2020-01-01 00:00:00Z]])

      conn = get(conn, Routes.project_path(conn, :index))
      assert redirected_to(conn) == Routes.auth_path(conn, :login)
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "signed out"

      conn = get(recycle(conn), Routes.auth_path(conn, :login))
      assert html_response(conn, 200) =~ "signed out"
    end

    @tag :auth_session
    test "signing out shows no notice", %{conn: conn, user: user} do
      conn = with_login(conn, user: user)
      conn = get(conn, Routes.auth_path(conn, :logout))
      conn = get(recycle(conn), Routes.project_path(conn, :index))
      assert redirected_to(conn) == Routes.auth_path(conn, :login)
      refute Phoenix.Flash.get(conn.assigns.flash, :info)
    end

    @tag :auth_session
    test "the box is checked by default and decides the lifetime", %{conn: conn, user: user} do
      conn = get(conn, Routes.auth_path(conn, :login))
      assert html_response(conn, 200) =~ ~r/name="user\[remember\]"[^>]*value="true"[^>]*checked/

      for {value, days} <- [{"true", 14}, {"false", 1}] do
        Repo.delete_all(Auth.Token)

        conn =
          post(build_conn(), Routes.auth_path(build_conn(), :post_login),
            user: %{email: user.email, password: "BatteryHorseStaple", remember: value}
          )

        assert redirected_to(conn) =~ "/"
        token = Repo.one!(Auth.Token)
        left = DateTime.diff(token.expires_at, DateTime.utc_now())
        assert_in_delta left, days * @day, 60
      end
    end
  end
end
