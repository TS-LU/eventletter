defmodule KeilaWeb.TwoFactorControllerTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo
  alias Keila.{Auth, Repo, TwoFactor}

  @password "BatteryHorseStaple"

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

  describe "sign-in with a second factor" do
    setup do
      {_root, user} = with_seed()
      %{user: user}
    end

    test "without a second factor the session starts as before", %{conn: conn, user: user} do
      conn = sign_in(conn, user)
      assert redirected_to(conn, 302) == Routes.project_path(conn, :index)
    end

    test "a correct password leads to the code step without a session", %{conn: conn, user: user} do
      enable(user)
      conn = sign_in(conn, user)
      assert redirected_to(conn, 302) == Routes.two_factor_path(conn, :code)
      assert is_nil(get_session(conn, :token))

      conn = conn |> recycle() |> get(Routes.two_factor_path(conn, :code))
      assert html_response(conn, 200) =~ "six-digit code"

      # Pages behind the sign-in are not reachable yet.
      conn = conn |> recycle() |> get(Routes.project_path(conn, :index))
      assert redirected_to(conn, 302) =~ Routes.auth_path(conn, :login)
    end

    test "the code step speaks the language of the account", %{conn: conn, user: user} do
      enable(user)
      {:ok, _} = Auth.set_user_locale(user.id, "lb")

      conn = sign_in(conn, user) |> recycle() |> put_req_header("accept-language", "de")
      page = get(conn, Routes.two_factor_path(conn, :code))
      assert html_response(page, 200) =~ ~s(<html lang="lb")
      assert html_response(page, 200) =~ "mat sechs Zifferen"

      wrong = post(conn, Routes.two_factor_path(conn, :post_code), two_factor: %{code: "abc"})
      assert html_response(wrong, 400) =~ "De Code ass net richteg"
    end

    test "a wrong password does not reach the code step", %{conn: conn, user: user} do
      enable(user)

      conn =
        post(conn, Routes.auth_path(conn, :post_login),
          user: %{email: user.email, password: "wrong"}
        )

      assert html_response(conn, 400)
      assert is_nil(get_session(conn, :two_factor_token))
    end

    test "a valid code starts the session", %{conn: conn, user: user} do
      {secret, _} = enable(user)
      conn = sign_in(conn, user) |> recycle()

      conn =
        post(conn, Routes.two_factor_path(conn, :post_code),
          two_factor: %{code: NimbleTOTP.verification_code(secret)}
        )

      assert redirected_to(conn, 302) == Routes.project_path(conn, :index)
      assert is_binary(get_session(conn, :token))
      assert is_nil(get_session(conn, :two_factor_token))

      refute_enqueued(
        worker: Keila.TwoFactor.NoticeWorker,
        args: %{"kind" => "recovery_code_used"}
      )
    end

    # Eventletter: the choice "Stay signed in" carries over the code step
    test "the code step keeps the choice to stay signed in", %{conn: conn, user: user} do
      {secret, _} = enable(user)

      for {remember, days} <- [{"false", 1}, {"true", 14}] do
        Repo.delete_all(Auth.Token)

        conn =
          conn
          |> recycle()
          |> post(Routes.auth_path(conn, :post_login),
            user: %{email: user.email, password: @password, remember: remember}
          )
          |> recycle()
          |> post(Routes.two_factor_path(conn, :post_code),
            two_factor: %{code: NimbleTOTP.verification_code(secret)}
          )

        token = Auth.find_token(get_session(conn, :token), "web.session")
        left = DateTime.diff(token.expires_at, DateTime.utc_now())
        assert_in_delta left, days * 24 * 60 * 60, 60
        # The same code is not accepted twice, so forget the used one
        Repo.update_all(Keila.TwoFactor.SecondFactor, set: [last_used_step: nil])
      end
    end

    test "a code step token used by a parallel request starts no session", %{
      conn: conn,
      user: user
    } do
      {secret, [recovery | _]} = enable(user)
      conn = sign_in(conn, user)
      key = get_session(conn, :two_factor_token)
      conn = recycle(conn)

      # A parallel request with the same session already finished the step.
      {:ok, _, :totp} = TwoFactor.complete_sign_in(key, NimbleTOTP.verification_code(secret))

      conn = post(conn, Routes.two_factor_path(conn, :post_code), two_factor: %{code: recovery})
      assert redirected_to(conn, 302) == Routes.auth_path(conn, :login)
      assert is_nil(get_session(conn, :token))
      assert TwoFactor.recovery_codes_left(user.id) == 10
    end

    test "codes are not written to the request log" do
      params = %{
        "two_factor" => %{"code" => "123456", "password" => "x"},
        "access_code" => "4711",
        "token" => "abc",
        "hmac" => "def",
        "user" => %{"current_password" => "x", "email" => "member@example.org"}
      }

      filtered = Phoenix.Logger.filter_values(params)
      assert filtered["two_factor"] == %{"code" => "[FILTERED]", "password" => "[FILTERED]"}
      assert filtered["access_code"] == "[FILTERED]"
      assert filtered["token"] == "[FILTERED]"
      assert filtered["hmac"] == "[FILTERED]"
      assert filtered["user"]["current_password"] == "[FILTERED]"
      assert filtered["user"]["email"] == "member@example.org"
    end

    test "a wrong code shows an error and starts no session", %{conn: conn, user: user} do
      enable(user)
      conn = sign_in(conn, user) |> recycle()
      conn = post(conn, Routes.two_factor_path(conn, :post_code), two_factor: %{code: "000000"})
      assert html_response(conn, 400) =~ "not correct"
      assert is_nil(get_session(conn, :token))
    end

    test "a recovery code starts the session and sends a notice", %{conn: conn, user: user} do
      {_secret, [code | _]} = enable(user)
      conn = sign_in(conn, user) |> recycle()
      conn = post(conn, Routes.two_factor_path(conn, :post_code), two_factor: %{code: code})
      assert redirected_to(conn, 302) == Routes.project_path(conn, :index)

      assert_enqueued(
        worker: Keila.TwoFactor.NoticeWorker,
        args: %{"user_id" => user.id, "kind" => "recovery_code_used"}
      )
    end

    test "five wrong codes lock the step", %{conn: conn, user: user} do
      {secret, _} = enable(user)
      conn = sign_in(conn, user) |> recycle()

      conn =
        Enum.reduce(1..5, conn, fn _, conn ->
          conn
          |> post(Routes.two_factor_path(conn, :post_code), two_factor: %{code: "000000"})
          |> recycle()
        end)

      conn =
        post(conn, Routes.two_factor_path(conn, :post_code),
          two_factor: %{code: NimbleTOTP.verification_code(secret)}
        )

      assert html_response(conn, 429) =~ "Too many wrong codes"
      assert is_nil(get_session(conn, :token))

      assert_enqueued(
        worker: Keila.TwoFactor.NoticeWorker,
        args: %{"user_id" => user.id, "kind" => "locked"}
      )
    end

    test "the code step state gives no access to protected pages or the API", %{
      conn: conn,
      user: user
    } do
      enable(user)
      conn = sign_in(conn, user)
      key = get_session(conn, :two_factor_token)
      assert is_binary(key)

      # Pages behind the sign-in, including those that render a LiveView.
      for path <- [
            Routes.project_path(conn, :index),
            Routes.account_path(conn, :edit),
            "/projects/np_unknown/campaigns"
          ] do
        conn = conn |> recycle() |> get(path)
        assert redirected_to(conn, 302) =~ Routes.auth_path(conn, :login)
      end

      # The key of the state is no session token, even when put in its place.
      conn =
        build_conn() |> init_test_session(%{token: key}) |> get(Routes.project_path(conn, :index))

      assert redirected_to(conn, 302) =~ Routes.auth_path(conn, :login)

      # The API only accepts project API keys.
      conn =
        build_conn()
        |> put_req_header("authorization", "Bearer " <> key)
        |> get("/api/v1/campaigns")

      assert conn.status == 403
    end

    test "an expired code step leads back to the password", %{conn: conn, user: user} do
      {secret, _} = enable(user)
      conn = sign_in(conn, user) |> recycle()

      Repo.update_all(Auth.Token,
        set: [
          expires_at:
            DateTime.utc_now() |> DateTime.add(-1, :second) |> DateTime.truncate(:second)
        ]
      )

      conn =
        post(conn, Routes.two_factor_path(conn, :post_code),
          two_factor: %{code: NimbleTOTP.verification_code(secret)}
        )

      assert redirected_to(conn, 302) == Routes.auth_path(conn, :login)
      assert is_nil(get_session(conn, :token))
    end

    test "the code step needs a correct password first", %{conn: conn} do
      conn = post(conn, Routes.two_factor_path(conn, :post_code), two_factor: %{code: "123456"})
      assert redirected_to(conn, 302) == Routes.auth_path(conn, :login)
    end

    test "a password reset does not turn the second factor off", %{conn: conn, user: user} do
      enable(user)
      {:ok, token} = Auth.create_token(%{scope: "auth.reset", user_id: user.id})

      conn =
        post(conn, Routes.auth_path(conn, :post_reset_change_password, token.key),
          user: %{password: "NewBatteryHorseStaple"}
        )

      assert html_response(conn, 200)
      assert TwoFactor.enabled?(user.id)

      conn =
        conn
        |> recycle()
        |> post(Routes.auth_path(conn, :post_login),
          user: %{email: user.email, password: "NewBatteryHorseStaple"}
        )

      assert redirected_to(conn, 302) == Routes.two_factor_path(conn, :code)
    end
  end

  describe "account settings" do
    test "changing the password needs the current password and a code", %{conn: conn} do
      conn = with_login(conn)
      user = conn.assigns.current_user
      {secret, _codes} = enable(user)

      conn = get(recycle(conn), Routes.account_path(conn, :edit))
      assert html_response(conn, 200) =~ "Code from the app or recovery code"

      conn =
        put(recycle(conn), Routes.account_path(conn, :post_edit),
          user: %{password: "AnotherBatteryHorseStaple", current_password: @password}
        )

      assert html_response(conn, 400) =~ "The code is not correct"

      conn =
        put(recycle(conn), Routes.account_path(conn, :post_edit),
          user: %{
            password: "AnotherBatteryHorseStaple",
            current_password: "wrong",
            code: NimbleTOTP.verification_code(secret)
          }
        )

      assert html_response(conn, 400) =~ "The password is not correct."

      conn =
        put(recycle(conn), Routes.account_path(conn, :post_edit),
          user: %{
            password: "AnotherBatteryHorseStaple",
            current_password: @password,
            code: NimbleTOTP.verification_code(secret)
          }
        )

      assert redirected_to(conn, 302) == Routes.account_path(conn, :edit)
      assert_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "password_changed"})
      conn = get(recycle(conn), Routes.account_path(conn, :edit))
      assert html_response(conn, 200) =~ "Two-factor sign-in is on."
      assert TwoFactor.enabled?(user.id)
    end

    test "another session cannot see or finish an unfinished setup", %{conn: conn} do
      conn = with_login(conn)
      user = conn.assigns.current_user

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_setup),
          two_factor: %{password: @password}
        )

      secret = TwoFactor.pending_secret(user.id, get_session(conn, :two_factor_setup))
      assert secret
      shown = TwoFactor.format_secret(secret)
      assert html_response(conn, 200) =~ shown

      # A second session of the same user, without the password step.
      {:ok, other} = Auth.create_token(%{scope: "web.session", user_id: user.id})
      other_conn = build_conn() |> init_test_session(%{token: other.key})

      other_conn =
        post(other_conn, Routes.two_factor_path(other_conn, :post_confirm),
          two_factor: %{code: "000000"}
        )

      assert redirected_to(other_conn, 302) == Routes.two_factor_path(other_conn, :show)
      refute other_conn.resp_body =~ shown

      other_conn =
        post(recycle(other_conn), Routes.two_factor_path(other_conn, :post_confirm),
          two_factor: %{code: NimbleTOTP.verification_code(secret)}
        )

      assert redirected_to(other_conn, 302) == Routes.two_factor_path(other_conn, :show)
      refute TwoFactor.enabled?(user.id)

      # The session that started the setup can still finish it.
      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_confirm),
          two_factor: %{code: NimbleTOTP.verification_code(secret)}
        )

      assert html_response(conn, 200) =~ "Recovery codes"
      assert TwoFactor.enabled?(user.id)
    end

    test "an unreadable secret can be replaced with the password and a recovery code", %{
      conn: conn
    } do
      conn = with_login(conn)
      user = conn.assigns.current_user
      {_secret, [recovery | _]} = enable(user)

      Repo.update_all(Keila.TwoFactor.SecondFactor, set: [encrypted_secret: <<1, 2, 3>>])

      conn = get(recycle(conn), Routes.two_factor_path(conn, :show))
      assert html_response(conn, 200) =~ "two-factor-unreadable"

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_replace),
          two_factor: %{password: "wrong", code: recovery}
        )

      assert html_response(conn, 400) =~ "password is not correct"

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_replace),
          two_factor: %{password: @password, code: recovery}
        )

      assert html_response(conn, 200) =~ "<svg"
      assert_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "disabled"})
      secret = TwoFactor.pending_secret(user.id, get_session(conn, :two_factor_setup))

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_confirm),
          two_factor: %{code: NimbleTOTP.verification_code(secret)}
        )

      assert html_response(conn, 200) =~ "Recovery codes"
      assert TwoFactor.enabled?(user.id)
      refute TwoFactor.secret_unreadable?(user.id)
    end

    test "setup needs the password and a valid code", %{conn: conn} do
      conn = with_login(conn)
      user = conn.assigns.current_user

      conn = get(conn, Routes.account_path(conn, :edit))
      assert html_response(conn, 200) =~ "Manage two-factor sign-in"

      conn = get(recycle(conn), Routes.two_factor_path(conn, :show))
      assert html_response(conn, 200) =~ "Set up two-factor sign-in"

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_setup),
          two_factor: %{password: "wrong"}
        )

      assert html_response(conn, 400) =~ "password is not correct"

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_setup),
          two_factor: %{password: @password}
        )

      html = html_response(conn, 200)
      assert html =~ "<svg"
      assert get_resp_header(conn, "cache-control") == ["no-store"]
      secret = TwoFactor.pending_secret(user.id, get_session(conn, :two_factor_setup))
      assert html =~ String.slice(Base.encode32(secret, padding: false), 0, 4)

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_confirm),
          two_factor: %{code: "000000"}
        )

      assert html_response(conn, 400) =~ "not correct"
      refute TwoFactor.enabled?(user.id)

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_confirm),
          two_factor: %{code: NimbleTOTP.verification_code(secret)}
        )

      html = html_response(conn, 200)
      assert html =~ "Recovery codes"
      assert length(Regex.scan(~r/select-all">\s*[a-z2-9]{5}-[a-z2-9]{5}\s*</, html)) == 10
      assert TwoFactor.enabled?(user.id)
      assert_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "enabled"})
    end

    test "turning off needs the password and a code", %{conn: conn} do
      conn = with_login(conn)
      user = conn.assigns.current_user
      {secret, _codes} = enable(user)

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_disable),
          two_factor: %{password: @password, code: "000000"}
        )

      assert html_response(conn, 400)
      assert TwoFactor.enabled?(user.id)

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_disable),
          two_factor: %{password: "wrong", code: NimbleTOTP.verification_code(secret)}
        )

      assert html_response(conn, 400) =~ "password is not correct"
      assert TwoFactor.enabled?(user.id)

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_disable),
          two_factor: %{password: @password, code: NimbleTOTP.verification_code(secret)}
        )

      assert redirected_to(conn, 302) == Routes.two_factor_path(conn, :show)
      refute TwoFactor.enabled?(user.id)
      assert_enqueued(worker: Keila.TwoFactor.NoticeWorker, args: %{"kind" => "disabled"})
    end

    test "new recovery codes need the password and a code", %{conn: conn} do
      conn = with_login(conn)
      user = conn.assigns.current_user
      {_secret, [first, second | _]} = enable(user)

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_recovery_codes),
          two_factor: %{password: @password, code: first}
        )

      assert html_response(conn, 200) =~ "Recovery codes"
      assert {:error, :invalid_code} = TwoFactor.verify(user.id, second)
      assert TwoFactor.recovery_codes_left(user.id) == 10
    end

    # Eventletter: the codes as a PDF file that is part of the page
    test "the page with new codes offers exactly these codes as a PDF", %{conn: conn} do
      conn = with_login(conn)
      {_secret, [first | _]} = enable(conn.assigns.current_user)

      conn =
        post(recycle(conn), Routes.two_factor_path(conn, :post_recovery_codes),
          two_factor: %{password: @password, code: first}
        )

      html = html_response(conn, 200)
      assert get_resp_header(conn, "cache-control") == ["no-store"]
      assert html =~ ~s(download="eventletter-recovery-codes.pdf")

      shown =
        Regex.scan(~r/<li class="select-all">\s*([^<\s]+)\s*</, html, capture: :all_but_first)

      [_, data] = Regex.run(~r{href="data:application/pdf;base64,([^"]+)"}, html)
      pdf = Base.decode64!(data)

      assert length(shown) == 10
      for [code] <- shown, do: assert(pdf =~ "(#{code}) Tj")
    end

    test "the pages need a session", %{conn: conn} do
      conn = get(conn, Routes.two_factor_path(conn, :show))
      assert redirected_to(conn, 302) =~ Routes.auth_path(conn, :login)
    end
  end

  describe "notice emails" do
    test "are built for every kind" do
      user = insert!(:user, email: "member@example.org")

      for kind <- [:enabled, :disabled, :recovery_code_used, :locked, :password_changed] do
        email = Keila.TwoFactor.NoticeWorker.build(user, kind)
        assert email.to == [{"", "member@example.org"}]
        assert email.text_body =~ "member@example.org"
      end
    end

    test "are translated" do
      user = insert!(:user, email: "member@example.org")

      Gettext.with_locale("de", fn ->
        email = Keila.TwoFactor.NoticeWorker.build(user, :recovery_code_used)
        assert email.subject == "Anmeldung mit einem Wiederherstellungscode"

        assert email.text_body =~
                 "Hallo,\n\nfür die Anmeldung bei deinem Konto member@example.org"
      end)

      Gettext.with_locale("fr", fn ->
        email = Keila.TwoFactor.NoticeWorker.build(user, :enabled)
        assert email.text_body =~ "Bonjour,\n\nla connexion en deux étapes"
      end)
    end
  end
end
