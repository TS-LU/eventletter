defmodule KeilaWeb.PasskeySignInControllerTest do
  use KeilaWeb.ConnCase, async: false
  import Ecto.Query
  alias Keila.PasskeyHelper, as: Helper
  alias Keila.{Auth, Repo, TwoFactor}
  alias Keila.TwoFactor.{Passkey, Passkeys}

  @password "BatteryHorseStaple"

  setup do
    {_root, user} = with_seed()
    device = Helper.authenticator()
    {user, secret} = enable(user)
    %{user: user, secret: secret, device: device}
  end

  defp enable(user) do
    {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(user.id)
    now = DateTime.utc_now() |> DateTime.add(-60, :second)
    code = NimbleTOTP.verification_code(secret, time: now)
    {:ok, _codes} = TwoFactor.confirm_setup(user.id, setup_id, code, now)
    {user, secret}
  end

  # A passkey as the browser creates it: stored on the device (`rk`) or not,
  # with or without the person checked (`uv`).
  defp add_passkey(user, device, opts \\ []) do
    {:ok, %{key: key, options: options}} = Passkeys.registration_options(user)

    answer =
      device
      |> Helper.attestation(options, uv: Keyword.get(opts, :uv, true))
      |> then(fn answer ->
        case Keyword.get(opts, :rk, true) do
          nil -> answer
          rk -> Map.put(answer, "discoverable", rk)
        end
      end)

    {:ok, passkey} = Passkeys.register(user.id, key, answer, "Phone")
    passkey
  end

  defp ask(conn) do
    conn = post(conn, Routes.passkey_sign_in_path(conn, :options), %{})
    {conn, json_response(conn, 200)}
  end

  defp answer(user, device, options, opts \\ []) do
    device
    |> Helper.assertion(%{challenge: options["challenge"]}, opts)
    |> Map.put("userHandle", Base.url_encode64(to_string(user.id), padding: false))
  end

  defp submit(conn, params) do
    conn |> recycle() |> post(Routes.passkey_sign_in_path(conn, :create), params)
  end

  defp sign_in(conn, user, device, opts \\ [], params \\ %{}) do
    {conn, options} = ask(conn)
    submit(conn, Map.merge(answer(user, device, options, opts), params))
  end

  defp login_page(conn),
    do: conn |> get(Routes.auth_path(conn, :login)) |> html_response(200)

  defp challenges(),
    do: Repo.all(from(t in Auth.Token, where: t.scope == "auth.passkey_challenge"))

  describe "adding a passkey" do
    test "a passkey stored on a device that checked the person signs in alone", %{
      user: user,
      device: device
    } do
      assert %{sign_in_alone: true} = add_passkey(user, device)
    end

    test "otherwise it is only a second step", %{user: user} do
      for opts <- [[rk: false], [rk: nil], [rk: "true"], [uv: false]] do
        assert %{sign_in_alone: false} = add_passkey(user, Helper.authenticator(), opts),
               inspect(opts)
      end
    end

    test "the browser is asked to store it and to say whether it did", %{user: user} do
      {:ok, %{options: options}} = Passkeys.registration_options(user)
      assert options.authenticatorSelection.residentKey == "preferred"
      assert options.extensions == %{credProps: true}
    end

    test "the settings say which passkey signs in alone", %{conn: conn} do
      conn = with_login(conn, user: insert!(:activated_user))
      {user, _secret} = enable(conn.assigns.current_user)
      add_passkey(user, Helper.authenticator())

      page = fn ->
        conn |> recycle() |> get(Routes.two_factor_path(conn, :show)) |> html_response(200)
      end

      html = page.()
      assert html =~ "Can sign in without a password"
      refute html =~ "passkey-second-step-hint"

      add_passkey(user, Helper.authenticator(), rk: false)
      html = page.()
      assert html =~ "Only as a second step"
      assert html =~ "passkey-second-step-hint"
    end
  end

  describe "sign-in page" do
    test "offers the passkey only when one of them signs in alone", %{
      conn: conn,
      user: user,
      device: device
    } do
      refute login_page(conn) =~ "data-passkey"

      add_passkey(user, device, rk: false)
      refute login_page(conn) =~ "data-passkey"

      add_passkey(user, Helper.authenticator())
      html = login_page(conn)
      assert html =~ "/js/passkey.js"

      block = html |> Floki.parse_document!() |> Floki.find("[data-passkey=sign-in]")
      # Hidden until the script finds that the browser supports passkeys
      assert Floki.attribute(block, "hidden") != []
      # Enter in the password field still signs in with the password
      assert block |> Floki.find("button") |> Floki.attribute("type") == ["button"]
    end

    test "offers nothing with TWO_FACTOR=off, and the actions refuse", %{
      conn: conn,
      user: user,
      device: device
    } do
      add_passkey(user, device)
      {conn_with_challenge, options} = ask(conn)

      with_mode(:off, fn ->
        refute login_page(conn) =~ "data-passkey"

        refused = post(conn, Routes.passkey_sign_in_path(conn, :options), %{})
        assert %{"error" => "unavailable"} = json_response(refused, 400)

        refused = submit(conn_with_challenge, answer(user, device, options))
        assert json_response(refused, 400)
        assert is_nil(get_session(refused, :token))
      end)
    end

    test "offers nothing in the demo", %{conn: conn, user: user, device: device} do
      add_passkey(user, device)
      old = System.get_env("DEMO_MODE")
      System.put_env("DEMO_MODE", "true")

      on_exit(fn ->
        if old, do: System.put_env("DEMO_MODE", old), else: System.delete_env("DEMO_MODE")
      end)

      refute login_page(conn) =~ "data-passkey"
      assert {:error, :unavailable} = Passkeys.sign_in_options()
    end
  end

  describe "signing in" do
    setup %{user: user, device: device} do
      %{passkey: add_passkey(user, device)}
    end

    test "starts the session without password and code", %{
      conn: conn,
      user: user,
      device: device,
      passkey: passkey
    } do
      {conn, options} = ask(conn)
      assert options["userVerification"] == "required"
      assert options["allowCredentials"] == []
      assert options["rpId"] == Passkeys.relying_party().id

      conn = submit(conn, answer(user, device, options))
      assert %{"redirect" => path} = json_response(conn, 200)
      assert path == Routes.project_path(conn, :index)
      assert get_session(conn, :token)
      assert is_nil(get_session(conn, :two_factor_token))

      conn = conn |> recycle() |> get(Routes.project_path(conn, :index))
      assert conn.assigns.current_user.id == user.id
      assert Repo.get!(Passkey, passkey.id).last_used_at
    end

    test "keeps the device signed in only when asked", %{conn: conn, user: user, device: device} do
      lifetime = fn remember ->
        conn = sign_in(conn, user, device, [], %{"remember" => remember})
        token = Auth.find_token(get_session(conn, :token), "web.session")
        DateTime.diff(token.expires_at, DateTime.utc_now(), :day)
      end

      assert lifetime.(true) > lifetime.(false)
    end

    test "needs the person to be checked, also with TWO_FACTOR=optional", %{
      conn: conn,
      user: user,
      device: device
    } do
      assert TwoFactor.mode() == :optional
      conn = sign_in(conn, user, device, uv: false)
      assert %{"error" => "invalid"} = json_response(conn, 400)
      assert is_nil(get_session(conn, :token))
    end

    test "refuses answers that do not fit", %{conn: conn, user: user, device: device} do
      wrong = [
        [bad_signature: true],
        [origin: "https://example.com"],
        [rp_id: "example.com"],
        [challenge: Base.url_encode64("other", padding: false)]
      ]

      for opts <- wrong do
        conn = sign_in(conn, user, device, opts)
        assert %{"error" => "invalid"} = json_response(conn, 400), inspect(opts)
        assert is_nil(get_session(conn, :token))
      end
    end

    test "refuses an unknown passkey and another account", %{
      conn: conn,
      user: user,
      device: device
    } do
      unknown = sign_in(conn, user, Helper.authenticator())
      assert %{"error" => "invalid"} = json_response(unknown, 400)

      other = insert!(:user)
      other_handle = Base.url_encode64(to_string(other.id), padding: false)

      for handle <- [other_handle, nil] do
        conn = sign_in(conn, user, device, [], %{"userHandle" => handle})
        assert %{"error" => "invalid"} = json_response(conn, 400)
        assert is_nil(get_session(conn, :token))
      end
    end

    test "takes a challenge only once", %{conn: conn, user: user, device: device} do
      {conn, options} = ask(conn)
      params = answer(user, device, options)

      first = submit(conn, params)
      assert json_response(first, 200)

      # The same request again, with the session cookie of before
      again = submit(conn, params)
      assert %{"error" => "expired"} = json_response(again, 400)
      assert is_nil(get_session(again, :token))
    end

    test "refuses an expired challenge and no challenge at all", %{
      conn: conn,
      user: user,
      device: device
    } do
      {asked, options} = ask(conn)
      past = DateTime.utc_now() |> DateTime.add(-1, :second) |> DateTime.truncate(:second)

      Repo.update_all(from(t in Auth.Token, where: t.scope == "auth.passkey_challenge"),
        set: [expires_at: past]
      )

      late = submit(asked, answer(user, device, options))
      assert %{"error" => "expired"} = json_response(late, 400)

      never =
        post(conn, Routes.passkey_sign_in_path(conn, :create), answer(user, device, options))

      assert %{"error" => "expired"} = json_response(never, 400)
    end

    test "the challenge of the second step does not sign in", %{user: user, device: device} do
      {:ok, %{key: key, options: options}} = Passkeys.authentication_options(user.id)

      assert {:error, :expired} =
               Passkeys.sign_in(key, answer(user, device, %{"challenge" => options.challenge}))
    end

    test "the challenge of the sign-in is no second step", %{user: user, device: device} do
      {:ok, %{key: key, options: options}} = Passkeys.sign_in_options()
      params = answer(user, device, %{"challenge" => options.challenge})
      assert {:error, :expired} = Passkeys.verify(user.id, key, params)
    end

    test "a locked second factor locks the passkey too", %{
      conn: conn,
      user: user,
      device: device
    } do
      for _ <- 1..TwoFactor.max_failed_attempts(), do: TwoFactor.verify(user.id, "000000")

      conn = sign_in(conn, user, device)
      assert %{"error" => "locked"} = json_response(conn, 429)
      assert is_nil(get_session(conn, :token))
    end

    test "client data that is no object is a wrong answer like any other", %{
      conn: conn,
      user: user,
      device: device
    } do
      for client_data <-
            Stream.cycle(["null", "[1]"]) |> Enum.take(TwoFactor.max_failed_attempts()) do
        params = %{"clientDataJSON" => Base.url_encode64(client_data, padding: false)}
        conn = sign_in(conn, user, device, [], params)

        assert %{"error" => "invalid"} = json_response(conn, 400)
      end

      assert %{"error" => "locked"} = json_response(sign_in(conn, user, device), 429)
    end

    test "wrong signatures of a known passkey lock", %{conn: conn, user: user, device: device} do
      for _ <- 1..TwoFactor.max_failed_attempts() do
        sign_in(conn, user, device, bad_signature: true)
      end

      assert %{"error" => "locked"} = json_response(sign_in(conn, user, device), 429)
    end

    test "a lock of the password does not stop the passkey", %{
      conn: conn,
      user: user,
      device: device
    } do
      for _ <- 1..10 do
        post(conn, Routes.auth_path(conn, :post_login),
          user: %{email: user.email, password: "wrong"}
        )
      end

      locked =
        post(conn, Routes.auth_path(conn, :post_login),
          user: %{email: user.email, password: @password}
        )

      assert locked.status == 429
      assert json_response(sign_in(conn, user, device), 200)
    end

    test "refuses a counter that did not grow", %{conn: conn, user: user, device: device} do
      assert json_response(sign_in(conn, user, device, sign_count: 5), 200)

      again = sign_in(conn, user, device, sign_count: 5)
      assert %{"error" => "invalid"} = json_response(again, 400)
    end

    test "ends with the second factor", %{conn: conn, user: user, device: device} do
      add_passkey(insert_other_with_factor(), Helper.authenticator())
      :ok = TwoFactor.disable(user.id)

      assert %{"error" => "invalid"} = json_response(sign_in(conn, user, device), 400)
    end

    test "keeps one open challenge per session and removes expired ones", %{conn: conn} do
      {conn, _} = ask(conn)
      {_conn, _} = conn |> recycle() |> ask()
      assert [_] = challenges()

      past = DateTime.utc_now() |> DateTime.add(-60, :second) |> DateTime.truncate(:second)
      Repo.update_all(Auth.Token, set: [expires_at: past])

      {_conn, _} = ask(build_conn())
      assert [%{user_id: nil}] = challenges()
    end

    test "works during maintenance", %{conn: conn, user: user, device: device} do
      {:ok, _} = Keila.Operations.Maintenance.enable("Back soon", 60, "test")
      assert json_response(sign_in(conn, user, device), 200)
    end
  end

  describe "a passkey that is only a second step" do
    setup %{user: user, device: device} do
      add_passkey(user, device, rk: false)
      # Another one signs in alone, so that the actions are open
      add_passkey(user, Helper.authenticator())
      :ok
    end

    test "says so after a valid answer and starts no session", %{
      conn: conn,
      user: user,
      device: device
    } do
      conn = sign_in(conn, user, device)
      assert %{"error" => "second_step_only"} = json_response(conn, 400)
      assert is_nil(get_session(conn, :token))
    end

    test "says nothing about itself after a wrong answer", %{
      conn: conn,
      user: user,
      device: device
    } do
      conn = sign_in(conn, user, device, bad_signature: true)
      assert %{"error" => "invalid"} = json_response(conn, 400)
    end
  end

  defp insert_other_with_factor() do
    {user, _secret} = enable(insert!(:user))
    user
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

  describe "after a password reset" do
    defp reset_password(conn, user) do
      {:ok, token} = Auth.create_token(%{scope: "auth.reset", user_id: user.id})

      post(conn, Routes.auth_path(conn, :post_reset_change_password, token.key),
        user: %{password: "AnotherHorseStaple"}
      )
    end

    defp remove(conn, passkey_id),
      do: post(recycle(conn), Routes.passkey_sign_in_path(conn, :remove, passkey_id))

    test "lists the passkeys that still sign in, with a button to remove them",
         %{conn: conn, user: user, device: device} do
      passkey = add_passkey(user, device)
      second = add_passkey(user, Helper.authenticator(), rk: false)
      {other, _secret} = enable(insert!(:activated_user))
      foreign = add_passkey(other, Helper.authenticator())

      conn = reset_password(conn, user)
      html = html_response(conn, 200)

      assert html =~ ~s(data-test="passkey-review")
      assert html =~ passkey.name
      assert html =~ Calendar.strftime(passkey.inserted_at, "%Y-%m-%d")
      assert html =~ Routes.passkey_sign_in_path(conn, :remove, passkey.id)
      refute html =~ Routes.passkey_sign_in_path(conn, :remove, second.id)
      refute html =~ Routes.passkey_sign_in_path(conn, :remove, foreign.id)
    end

    test "shows nothing without such a passkey", %{conn: conn, user: user, device: device} do
      add_passkey(user, device, rk: false)

      conn = reset_password(conn, user)

      assert html = html_response(conn, 200)
      refute html =~ ~s(data-test="passkey-review")
      refute get_session(conn, :passkey_review)
    end

    test "removes a passkey and sends the notice", %{conn: conn, user: user, device: device} do
      passkey = add_passkey(user, device)

      conn = conn |> reset_password(user) |> remove(passkey.id)

      assert html = html_response(conn, 200)
      assert html =~ ~s(data-test="passkey-review-notice")
      refute html =~ ~s(data-test="passkey-review")
      assert Passkeys.list(user.id) == []

      assert Repo.exists?(
               from(j in Oban.Job, where: fragment("?->>'kind'", j.args) == "passkey_removed")
             )
    end

    test "removing a passkey ends the sessions, also one that it started",
         %{conn: conn, user: user, device: device} do
      passkey = add_passkey(user, device)
      reviewed = reset_password(conn, user)

      intruder = sign_in(build_conn(), user, device)
      assert intruder |> recycle() |> get("/") |> html_response(200)

      assert reviewed |> remove(passkey.id) |> html_response(200)

      assert intruder |> recycle() |> get("/") |> redirected_to() =~ "/auth/login"
      refute Repo.exists?(from(t in Auth.Token, where: t.scope == "web.session"))
    end

    test "removes no passkey that is only a second step",
         %{conn: conn, user: user, device: device} do
      add_passkey(user, device)
      second_step = add_passkey(user, Helper.authenticator(), rk: false)
      reviewed = reset_password(conn, user)
      intruder = sign_in(build_conn(), user, device)

      assert reviewed |> remove(second_step.id) |> html_response(200)

      assert Enum.any?(Passkeys.list(user.id), &(&1.id == second_step.id))
      assert intruder |> recycle() |> get("/") |> html_response(200)
    end

    test "removes no passkey of another account", %{conn: conn, user: user, device: device} do
      add_passkey(user, device)
      {other, _secret} = enable(insert!(:activated_user))
      foreign = add_passkey(other, Helper.authenticator())

      conn = conn |> reset_password(user) |> remove(foreign.id)

      assert html_response(conn, 200)
      assert [_] = Passkeys.list(other.id)
      assert [_] = Passkeys.list(user.id)
    end

    test "needs the reset in this browser", %{conn: conn, user: user, device: device} do
      passkey = add_passkey(user, device)
      reset_password(conn, user)

      conn = post(build_conn(), Routes.passkey_sign_in_path(conn, :remove, passkey.id))

      assert redirected_to(conn) == Routes.auth_path(conn, :login)
      assert [_] = Passkeys.list(user.id)
    end

    test "the permission ends after a while and with the next password change",
         %{conn: conn, user: user, device: device} do
      passkey = add_passkey(user, device)
      reviewed = reset_password(conn, user)

      Repo.update_all(from(t in Auth.Token, where: t.scope == "auth.passkey_challenge"),
        set: [expires_at: DateTime.add(DateTime.utc_now(:second), -1)]
      )

      assert reviewed |> remove(passkey.id) |> redirected_to() =~ "/auth/login"

      reviewed = reset_password(conn, user)
      {:ok, _} = Auth.update_user_password(user.id, %{password: "YetAnotherHorse1"})

      assert reviewed |> remove(passkey.id) |> redirected_to() =~ "/auth/login"
      assert [_] = Passkeys.list(user.id)
    end
  end
end
