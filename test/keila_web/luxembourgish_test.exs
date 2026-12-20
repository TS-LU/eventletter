defmodule KeilaWeb.LuxembourgishTest do
  # Luxembourgish can be chosen in the interface, but only some catalogs exist.
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Auth

  @valid_hcaptcha "10000000-aaaa-bbbb-cccc-000000000001"

  setup do
    {_root, user} = with_seed()
    on_exit(fn -> Gettext.put_locale("en") end)
    %{user: user}
  end

  describe "language list" do
    test "offers Luxembourgish with its own name" do
      assert {"Lëtzebuergesch", "lb"} in KeilaWeb.Gettext.available_locales()
      assert "lb" in Application.get_env(:keila, KeilaWeb.Gettext)[:locales]
    end

    test "the account page offers it and saves it", %{conn: conn, user: user} do
      conn = with_login(conn, user: user)
      html = conn |> get(Routes.account_path(conn, :edit)) |> html_response(200)
      assert html =~ ~s(<option value="lb">Lëtzebuergesch</option>)

      user_id = conn.assigns.current_user.id

      conn =
        put(conn, Routes.account_path(conn, :post_edit), %{"user" => %{"locale" => "lb"}})

      assert redirected_to(conn) == Routes.account_path(conn, :edit)
      assert %{locale: "lb"} = Auth.get_user(user_id)

      # The next page is in Luxembourgish where texts exist and in English otherwise
      html = conn |> recycle() |> get(Routes.account_path(conn, :edit)) |> html_response(200)
      assert html =~ ~s(<html lang="lb")
      assert html =~ ~r/<option[^>]*selected[^>]*value="lb"|<option[^>]*value="lb"[^>]*selected/
      assert html =~ "Change Password"
    end
  end

  describe "texts without a Luxembourgish catalog" do
    test "stay English and are never empty" do
      Gettext.put_locale(KeilaWeb.Gettext.Backend, "lb")

      # Domains without any lb file
      assert Gettext.dgettext(KeilaWeb.Gettext.Backend, "default", "Sign in") == "Sign in"
      assert Gettext.dgettext(KeilaWeb.Gettext.Backend, "auth", "Not found") == "Not found"
      assert Gettext.dgettext(KeilaWeb.Gettext.Backend, "two_factor", "Sign in") == "Sign in"

      # A text that has a catalog but no translation yet
      assert Gettext.dgettext(KeilaWeb.Gettext.Backend, "eventletter", "A heading") ==
               "A heading"

      # Existing Luxembourgish texts are used
      assert Gettext.dgettext(KeilaWeb.Gettext.Backend, "events", "Hello,") == "Moien,"
    end

    test "pages render with ?lang=lb", %{conn: conn} do
      for path <- [Routes.auth_path(conn, :login), Routes.auth_path(conn, :register)] do
        html = conn |> get(path <> "?lang=lb") |> html_response(200)
        assert html =~ ~s(<html lang="lb")
        assert html =~ "EventLetter"
      end

      conn = get(conn, Routes.auth_path(conn, :login) <> "?lang=lb")
      assert get_session(conn, :locale) == "lb"
    end

    test "a browser with Luxembourgish first gets German", %{conn: conn} do
      html =
        conn
        |> put_req_header("accept-language", "lb-LU,de;q=0.8")
        |> get(Routes.auth_path(conn, :login))
        |> html_response(200)

      assert html =~ ~s(<html lang="de")
    end
  end

  describe "emails in Luxembourgish" do
    test "the sign-up form keeps the language of the visitor", %{conn: conn} do
      html = conn |> get(Routes.auth_path(conn, :register) <> "?lang=lb") |> html_response(200)
      assert html =~ ~s(name="user[locale]")
      assert html =~ ~s(value="lb")
    end

    test "registration in Luxembourgish sends the activation email in that language", %{
      conn: conn
    } do
      conn =
        post(conn, Routes.auth_path(conn, :register) <> "?lang=lb",
          user: %{"email" => "lb-new@example.com", "password" => @password, "locale" => "lb"},
          "h-captcha-response": @valid_hcaptcha
        )

      assert html_response(conn, 200)
      assert_enqueued(worker: Keila.Auth.SystemMailerWorker, args: %{"locale" => "lb"})
      assert %{success: 1} = Oban.drain_queue(queue: :system_mailer)

      {:email, email} = assert_email_sent()
      assert [{"", "lb-new@example.com"}] == email.to
      assert email.text_body =~ ~r{https?://\S+/auth/activate/\S+}
      assert email.subject == "Bestätegt Äre Kont"
      assert email.text_body =~ "Wann Dir kee Kont erstallt hutt, ignoréiert dës E-Mail."
      assert email.html_body =~ ~s(<html lang="lb")
      refute email.text_body =~ "%{"
      assert %{locale: "lb"} = Auth.find_user_by_email("lb-new@example.com")
    end

    test "a password reset in Luxembourgish is sent with the language of the page", %{
      conn: conn
    } do
      user = insert!(:user, locale: "lb")

      conn =
        post(conn, Routes.auth_path(conn, :reset) <> "?lang=lb",
          user: %{email: user.email},
          "h-captcha-response": @valid_hcaptcha
        )

      assert html_response(conn, 200)
      assert_enqueued(worker: Keila.Auth.SystemMailerWorker, args: %{"locale" => "lb"})
      assert %{success: 1} = Oban.drain_queue(queue: :system_mailer)

      {:email, email} = assert_email_sent()
      assert email.subject == "Setzt Äert Passwuert zeréck"
      assert email.text_body =~ ~r{https?://\S+/auth/reset/\S+}
      assert email.text_body =~ "Leet en neit Passwuert fir Äre Kont fest."
      refute email.html_body =~ "%{"
    end
  end
end
