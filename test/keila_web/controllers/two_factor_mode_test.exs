defmodule KeilaWeb.TwoFactorModeTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo
  import ExUnit.CaptureIO
  alias Keila.{Repo, TwoFactor}

  @password "BatteryHorseStaple"

  setup do
    on_exit(fn -> Application.delete_env(:keila, Keila.TwoFactor) end)
    :ok
  end

  defp set_mode(mode), do: Application.put_env(:keila, Keila.TwoFactor, mode: mode)

  defp enable(user) do
    {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
    now = DateTime.utc_now() |> DateTime.add(-60, :second)

    {:ok, codes} =
      TwoFactor.confirm_setup(
        user.id,
        setup_id,
        NimbleTOTP.verification_code(secret, time: now),
        now
      )

    {secret, codes}
  end

  defp sign_in(conn, user) do
    post(conn, Routes.auth_path(conn, :post_login),
      user: %{email: user.email, password: @password}
    )
  end

  test "the default mode is optional" do
    assert TwoFactor.mode() == :optional
  end

  describe "TWO_FACTOR=required" do
    setup do
      set_mode(:required)
      {_root, user} = with_seed()
      %{user: user}
    end

    test "a user without a second factor has to set it up before the session starts", %{
      conn: conn,
      user: user
    } do
      conn = sign_in(conn, user)
      assert redirected_to(conn, 302) == Routes.two_factor_path(conn, :code)
      assert is_nil(get_session(conn, :token))

      conn = conn |> recycle() |> get(Routes.two_factor_path(conn, :code))
      assert html_response(conn, 200) =~ "two-factor sign-in is required"
      setup_id = get_session(conn, :two_factor_setup)
      secret = TwoFactor.pending_secret(user.id, setup_id)
      assert secret

      # Reloading the page keeps the same secret.
      conn = conn |> recycle() |> get(Routes.two_factor_path(conn, :code))
      assert TwoFactor.pending_secret(user.id, setup_id) == secret

      conn =
        conn
        |> recycle()
        |> post(Routes.two_factor_path(conn, :post_required_setup), two_factor: %{code: "000000"})

      assert html_response(conn, 400) =~ "not correct"
      assert is_nil(get_session(conn, :token))

      conn =
        conn
        |> recycle()
        |> post(Routes.two_factor_path(conn, :post_required_setup),
          two_factor: %{code: NimbleTOTP.verification_code(secret)}
        )

      assert html_response(conn, 200) =~ "Recovery codes"
      assert is_binary(get_session(conn, :token))
      assert TwoFactor.enabled?(user.id)
      assert_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "enabled"})
    end

    test "the setup at sign-in is bound to the session that shows it", %{conn: conn, user: user} do
      conn = sign_in(conn, user) |> recycle() |> get(Routes.two_factor_path(conn, :code))
      first = TwoFactor.pending_secret(user.id, get_session(conn, :two_factor_setup))
      assert first

      # A second sign-in replaces the unfinished setup with a new secret.
      other = sign_in(build_conn(), user) |> recycle() |> get(Routes.two_factor_path(conn, :code))
      second = TwoFactor.pending_secret(user.id, get_session(other, :two_factor_setup))
      assert second && second != first
      refute html_response(other, 200) =~ TwoFactor.format_secret(first)

      conn =
        conn
        |> recycle()
        |> post(Routes.two_factor_path(conn, :post_required_setup),
          two_factor: %{code: NimbleTOTP.verification_code(first)}
        )

      assert redirected_to(conn, 302) == Routes.two_factor_path(conn, :code)
      assert is_nil(get_session(conn, :token))
      refute TwoFactor.enabled?(user.id)
    end

    test "the setup at sign-in needs the password step first", %{conn: conn} do
      conn =
        post(conn, Routes.two_factor_path(conn, :post_required_setup),
          two_factor: %{code: "123456"}
        )

      assert redirected_to(conn, 302) == Routes.auth_path(conn, :login)
    end

    test "a user with a second factor gets the code step", %{conn: conn, user: user} do
      enable(user)
      conn = sign_in(conn, user) |> recycle() |> get(Routes.two_factor_path(conn, :code))
      assert html_response(conn, 200) =~ "six-digit code"
    end
  end

  describe "TWO_FACTOR=required in the account settings" do
    test "an unreadable secret can be replaced in the account settings", %{conn: conn} do
      conn = with_login(conn)
      user = conn.assigns.current_user
      {_secret, [recovery | _]} = enable(user)
      set_mode(:required)
      Repo.update_all(Keila.TwoFactor.SecondFactor, set: [encrypted_secret: <<1, 2, 3>>])

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_replace),
          two_factor: %{password: @password, code: recovery}
        )

      assert html_response(conn, 200) =~ "<svg"
      assert TwoFactor.pending_secret(user.id, get_session(conn, :two_factor_setup))

      assert_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "disabled"})

      Gettext.with_locale("en", fn ->
        notice = Keila.TwoFactor.NoticeWorker.build(user, :disabled)
        assert notice.text_body =~ "turned off"
        refute notice.text_body =~ "password only"
      end)
    end

    test "the turn-off form is hidden and refused", %{conn: conn} do
      conn = with_login(conn)
      user = conn.assigns.current_user
      {secret, _} = enable(user)
      set_mode(:required)

      # The session from before stays valid.
      conn = get(recycle(conn), Routes.two_factor_path(conn, :show))
      html = html_response(conn, 200)
      assert html =~ "required on this instance"
      refute html =~ "two-factor-disable"

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_disable),
          two_factor: %{password: @password, code: NimbleTOTP.verification_code(secret)}
        )

      assert redirected_to(conn, 302) == Routes.two_factor_path(conn, :show)
      assert TwoFactor.enabled?(user.id)
    end
  end

  describe "TWO_FACTOR=off" do
    test "no code step and no setup; secrets stay stored", %{conn: conn} do
      {_root, user} = with_seed()
      enable(user)
      set_mode(:off)

      conn = sign_in(conn, user)
      assert redirected_to(conn, 302) == Routes.project_path(conn, :index)

      conn = get(recycle(conn), Routes.two_factor_path(conn, :show))
      assert html_response(conn, 200) =~ "turned off on this instance"

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_setup),
          two_factor: %{password: @password}
        )

      assert redirected_to(conn, 302) == Routes.two_factor_path(conn, :show)
      assert TwoFactor.enabled?(user.id)

      set_mode(:optional)
      conn = sign_in(build_conn(), user)
      assert redirected_to(conn, 302) == Routes.two_factor_path(conn, :code)
    end
  end

  describe "operator reset" do
    test "removes the second factor of one account, found case-insensitively" do
      {_root, user} = with_seed()
      enable(user)

      output =
        capture_io(fn ->
          assert :ok = Keila.TwoFactor.Release.reset(" " <> String.upcase(user.email))
        end)

      assert output =~ "removed"
      refute TwoFactor.enabled?(user.id)
      assert_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "reset"})

      assert capture_io(fn ->
               assert {:error, :not_enabled} = Keila.TwoFactor.Release.reset(user.email)
             end) =~ "no second factor"

      assert capture_io(fn ->
               assert {:error, :user_not_found} =
                        Keila.TwoFactor.Release.reset("nobody@example.org")
             end) =~ "No user"
    end
  end
end
