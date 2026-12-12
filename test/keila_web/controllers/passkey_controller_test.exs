defmodule KeilaWeb.PasskeyControllerTest do
  use KeilaWeb.ConnCase, async: false
  use Oban.Testing, repo: Keila.Repo
  alias Keila.PasskeyHelper, as: Helper
  alias Keila.TwoFactor
  alias Keila.TwoFactor.{NoticeWorker, Passkeys}

  @password "BatteryHorseStaple"

  setup do
    %{device: Helper.authenticator()}
  end

  defp enable(user) do
    {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
    now = DateTime.utc_now() |> DateTime.add(-60, :second)
    code = NimbleTOTP.verification_code(secret, time: now)
    {:ok, codes} = TwoFactor.confirm_setup(user.id, setup_id, code, now)
    {user, codes}
  end

  defp add_passkey(user, device) do
    {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)
    {:ok, passkey} = Passkeys.register(user.id, key, Helper.attestation(device, options), "Phone")
    passkey
  end

  describe "account settings" do
    setup %{conn: conn} do
      conn = with_login(conn)
      {user, [code | _]} = enable(conn.assigns.current_user)
      %{conn: conn, user: user, code: code}
    end

    test "adds a passkey with the password and a code", %{
      conn: conn,
      user: user,
      device: device,
      code: code
    } do
      conn = get(recycle(conn), Routes.passkey_path(conn, :options))
      options = json_response(conn, 200)
      assert options["attestation"] == "none"
      assert options["rp"]["id"] == Passkeys.relying_party().id

      answer =
        Helper.attestation(device, %{challenge: options["challenge"]})
        |> Map.merge(%{"password" => @password, "code" => code, "name" => "Laptop"})

      conn = conn |> recycle() |> post(Routes.passkey_path(conn, :create), answer)
      assert %{"redirect" => path} = json_response(conn, 200)
      assert path == Routes.two_factor_path(conn, :show)
      assert [%{name: "Laptop"}] = Passkeys.list(user.id)

      assert_enqueued(
        worker: NoticeWorker,
        args: %{"user_id" => user.id, "kind" => "passkey_added"}
      )
    end

    test "refuses a wrong password and saves nothing", %{conn: conn, user: user, device: device} do
      conn = get(recycle(conn), Routes.passkey_path(conn, :options))
      options = json_response(conn, 200)

      answer =
        Helper.attestation(device, %{challenge: options["challenge"]})
        |> Map.merge(%{"password" => "wrong", "name" => "Laptop"})

      conn = conn |> recycle() |> post(Routes.passkey_path(conn, :create), answer)
      assert %{"error" => "wrong_password"} = json_response(conn, 400)
      assert Passkeys.count(user.id) == 0
    end

    test "refuses a missing or wrong code and saves nothing", %{
      conn: conn,
      user: user,
      device: device
    } do
      conn = get(recycle(conn), Routes.passkey_path(conn, :options))
      options = json_response(conn, 200)

      answer =
        Helper.attestation(device, %{challenge: options["challenge"]})
        |> Map.merge(%{"password" => @password, "name" => "Laptop"})

      conn = conn |> recycle() |> post(Routes.passkey_path(conn, :create), answer)
      assert %{"error" => "invalid_code"} = json_response(conn, 400)

      conn =
        conn
        |> recycle()
        |> post(Routes.passkey_path(conn, :create), Map.put(answer, "code", "0000000000"))

      assert %{"error" => "invalid_code"} = json_response(conn, 400)
      assert Passkeys.count(user.id) == 0
    end

    test "lists passkeys on the settings page", %{conn: conn, user: user, device: device} do
      add_passkey(user, device)
      conn = conn |> recycle() |> get(Routes.two_factor_path(conn, :show))
      html = html_response(conn, 200)
      assert html =~ "Phone"
      assert html =~ "/js/passkey.js"
      assert html =~ "data-test=\"passkey-add\""
    end

    test "removes a passkey with the password", %{conn: conn, user: user, device: device} do
      passkey = add_passkey(user, device)

      conn =
        post(recycle(conn), Routes.passkey_path(conn, :delete, passkey.id),
          two_factor: %{password: "wrong"}
        )

      assert redirected_to(conn) == Routes.two_factor_path(conn, :show)
      assert Passkeys.count(user.id) == 1

      conn =
        conn
        |> recycle()
        |> post(Routes.passkey_path(conn, :delete, passkey.id),
          two_factor: %{password: @password}
        )

      assert redirected_to(conn) == Routes.two_factor_path(conn, :show)
      assert Passkeys.count(user.id) == 0

      assert_enqueued(
        worker: NoticeWorker,
        args: %{"user_id" => user.id, "kind" => "passkey_removed"}
      )
    end

    test "another user cannot remove the passkey", %{conn: conn, user: user, device: device} do
      passkey = add_passkey(user, device)
      conn = with_login(conn, user: insert!(:user))

      conn =
        post(conn, Routes.passkey_path(conn, :delete, passkey.id),
          two_factor: %{password: "wrong"}
        )

      assert redirected_to(conn)
      assert Passkeys.count(user.id) == 1
    end

    test "nothing works with TWO_FACTOR=off", %{conn: conn} do
      with_mode(:off, fn ->
        conn = conn |> recycle() |> get(Routes.passkey_path(conn, :options))
        assert json_response(conn, 400)
      end)
    end
  end

  describe "sign-in" do
    setup %{device: device} do
      {_root, user} = with_seed()
      {user, _codes} = enable(user)
      add_passkey(user, device)
      %{user: user}
    end

    defp to_code_step(conn, user) do
      conn
      |> post(Routes.auth_path(conn, :post_login),
        user: %{email: user.email, password: @password}
      )
      |> recycle()
    end

    test "the code step offers the passkey", %{conn: conn, user: user} do
      conn = to_code_step(conn, user) |> get(Routes.two_factor_path(conn, :code))
      html = html_response(conn, 200)
      assert html =~ "data-passkey=\"login\""
      assert html =~ "/js/passkey.js"
    end

    test "the code step without a passkey has no passkey button", %{
      conn: conn,
      user: user
    } do
      Keila.Repo.delete_all(Keila.TwoFactor.Passkey)

      html =
        to_code_step(conn, user) |> get(Routes.two_factor_path(conn, :code)) |> html_response(200)

      refute html =~ "data-passkey"
    end

    test "a correct passkey starts the session", %{conn: conn, user: user, device: device} do
      conn = to_code_step(conn, user)
      conn = get(conn, Routes.passkey_path(conn, :sign_in_options))
      options = json_response(conn, 200)
      assert [%{"type" => "public-key"}] = options["allowCredentials"]

      answer = Helper.assertion(device, %{challenge: options["challenge"]})
      conn = conn |> recycle() |> post(Routes.passkey_path(conn, :sign_in), answer)
      assert %{"redirect" => path} = json_response(conn, 200)
      assert path == Routes.project_path(conn, :index)
      assert get_session(conn, :token)

      conn = conn |> recycle() |> get(Routes.project_path(conn, :index))
      assert html_response(conn, 200)
    end

    test "a wrong passkey starts no session", %{conn: conn, user: user, device: device} do
      conn = to_code_step(conn, user)
      conn = get(conn, Routes.passkey_path(conn, :sign_in_options))
      options = json_response(conn, 200)

      answer = Helper.assertion(device, %{challenge: options["challenge"]}, bad_signature: true)
      conn = conn |> recycle() |> post(Routes.passkey_path(conn, :sign_in), answer)
      assert %{"error" => "invalid"} = json_response(conn, 400)
      assert is_nil(get_session(conn, :token))
    end

    test "five wrong passkeys lock the step", %{conn: conn, user: user, device: device} do
      conn = to_code_step(conn, user)

      conn =
        Enum.reduce(1..TwoFactor.max_failed_attempts(), conn, fn _, conn ->
          conn = conn |> recycle() |> get(Routes.passkey_path(conn, :sign_in_options))
          options = json_response(conn, 200)

          answer =
            Helper.assertion(device, %{challenge: options["challenge"]}, bad_signature: true)

          conn |> recycle() |> post(Routes.passkey_path(conn, :sign_in), answer)
        end)

      conn = conn |> recycle() |> get(Routes.passkey_path(conn, :sign_in_options))
      options = json_response(conn, 200)
      answer = Helper.assertion(device, %{challenge: options["challenge"]})
      conn = conn |> recycle() |> post(Routes.passkey_path(conn, :sign_in), answer)
      assert %{"error" => "locked"} = json_response(conn, 429)
    end

    test "without the password step there are no options", %{conn: conn} do
      conn = get(conn, Routes.passkey_path(conn, :sign_in_options))
      assert json_response(conn, 400)
    end
  end

  defp with_mode(mode, fun) do
    old = Application.get_env(:keila, TwoFactor, [])
    Application.put_env(:keila, TwoFactor, Keyword.put(old, :mode, mode))

    try do
      fun.()
    after
      Application.put_env(:keila, TwoFactor, old)
    end
  end
end
