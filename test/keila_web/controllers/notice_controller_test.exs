defmodule KeilaWeb.NoticeControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  alias Keila.Notices
  alias Keila.Notices.Acknowledgement
  alias Keila.Repo

  @password "BatteryHorseStaple"
  @valid_hcaptcha "10000000-aaaa-bbbb-cccc-000000000001"

  setup %{conn: conn} do
    {root, user} = with_seed()
    old = Application.get_env(:keila, Notices)
    Application.put_env(:keila, Notices, install_notice: true)
    on_exit(fn -> Application.put_env(:keila, Notices, old) end)

    {admin_conn, _} = with_login_and_project(conn, user: root)
    {user_conn, _} = with_login_and_project(conn, user: user)
    %{admin_conn: admin_conn, user_conn: user_conn, root: root, conn: conn}
  end

  describe "important notes before the start" do
    test "an administrator is sent to the page until the notice is acknowledged", %{
      admin_conn: conn
    } do
      assert redirected_to(get(conn, "/")) == "/admin/notice"
      assert redirected_to(get(conn, "/account/licence")) == "/admin/notice"
    end

    test "other users are not sent there", %{user_conn: conn} do
      assert conn |> get("/account/licence") |> response(200)
    end

    test "the page leaves the way out and shows the text with the safe fallbacks", %{
      admin_conn: conn
    } do
      html = conn |> get("/admin/notice") |> html_response(200)

      assert html =~ "Important notes before the start"
      assert html =~ "do not create any additional terms of use"
      assert html =~ "do not limit your rights under the AGPL"
      assert html =~ "data-notice-jump"
      assert html =~ ~s(href="#notice-text-end")
      assert html =~ ~s(id="notice-text-end")
      assert html =~ ~s(tabindex="0")
      assert html =~ "I have taken note of these notes."
      refute html =~ "understood"
      # the box is not ticked and not disabled in the markup: without
      # JavaScript the page still works
      assert html =~ ~r/<input[^>]*data-notice-ack/
      refute html =~ ~r/<input[^>]*data-notice-ack[^>]*checked/
      refute html =~ ~r/<input[^>]*data-notice-ack[^>]*disabled/

      assert conn |> get("/auth/logout") |> redirected_to() != "/admin/notice"
    end

    test "without the box the notice stays pending", %{admin_conn: conn} do
      notice = Notices.install_notice("en")

      conn = post(conn, "/admin/notice", %{"hash" => notice.hash})

      assert html_response(conn, 400) =~ "tick the box"
      assert Notices.install_pending?()
    end

    test "a hash of another text does not count", %{admin_conn: conn} do
      conn = post(conn, "/admin/notice", %{"acknowledged" => "true", "hash" => "other"})

      assert html_response(conn, 400) =~ "tick the box"
      assert Notices.install_pending?()
    end

    test "the acknowledgement records version, hash, time and account", %{
      admin_conn: conn,
      root: root
    } do
      notice = Notices.install_notice("en")

      result = post(conn, "/admin/notice", %{"acknowledged" => "true", "hash" => notice.hash})

      assert redirected_to(result) == "/"
      refute Notices.install_pending?()

      assert %Acknowledgement{} = ack = Repo.one!(Acknowledgement)
      assert ack.kind == "install"
      assert ack.version == notice.version
      assert ack.text_hash == notice.hash
      assert ack.locale == "en"
      assert ack.user_id == root.id
      assert ack.user_email == root.email
      assert ack.inserted_at

      # afterwards the administrator gets to the screens, and can read the text
      assert conn |> get("/account/licence") |> response(200)
      html = conn |> get("/admin/notice") |> html_response(200)
      assert html =~ "Taken note of on"
      assert html =~ "do not create any additional terms of use"
    end

    test "a second acknowledgement is not recorded again", %{admin_conn: conn} do
      notice = Notices.install_notice("en")
      params = %{"acknowledged" => "true", "hash" => notice.hash}
      post(conn, "/admin/notice", params)
      post(conn, "/admin/notice", params)

      assert Repo.aggregate(Acknowledgement, :count) == 1
    end

    test "a user who is not an administrator finds no page", %{user_conn: conn} do
      assert_error_sent(404, fn -> get(conn, "/admin/notice") end)
      assert_error_sent(404, fn -> post(conn, "/admin/notice", %{"acknowledged" => "true"}) end)
    end

    test "a new version of the text asks again", %{admin_conn: conn} do
      dir = Path.join(System.tmp_dir!(), "notices-#{System.unique_integer([:positive])}")
      File.mkdir_p!(dir)
      on_exit(fn -> File.rm_rf!(dir) end)
      File.write!(Path.join(dir, "install.en.md"), "First text. Without terms.")
      Application.put_env(:keila, Notices, install_notice: true, dir: dir)

      notice = Notices.install_notice("en")
      post(conn, "/admin/notice", %{"acknowledged" => "true", "hash" => notice.hash})
      refute Notices.install_pending?()

      File.write!(Path.join(dir, "install.en.md"), "Second text. Without terms.")
      assert Notices.install_pending?()
      assert redirected_to(get(conn, "/")) == "/admin/notice"
    end

    test "the text is shown in the language of the user, with fallbacks" do
      assert Notices.install_notice("de").html =~ "keine zusätzlichen Nutzungsbedingungen"
      assert Notices.install_notice("fr").html =~ "ne créent aucune condition"
      assert Notices.install_notice("lb").locale == "lb"
      assert Notices.install_notice("lb").html =~ "Benotzungsbedéngungen"
      assert Notices.install_notice("xx").locale == "en"
      assert Notices.install_notice("en").version == Notices.install_notice("de").version
      refute Notices.install_notice("en").hash == Notices.install_notice("de").hash
    end

    test "a managed instance shows its own notes and asks once more", %{admin_conn: conn} do
      own = Notices.install_notice("en")
      post(conn, "/admin/notice", %{"acknowledged" => "true", "hash" => own.hash})
      refute Notices.install_pending?()

      Application.put_env(:keila, Notices, install_notice: true, managed: true)

      assert Notices.install_pending?()
      assert Notices.install_notice("en").html =~ "This instance is run for you"
      assert Notices.install_notice("de").html =~ "Diese Instanz wird für Sie betrieben"
      assert Notices.install_notice("fr").html =~ "Cette instance est exploitée pour vous"
      assert Notices.install_notice("lb").html =~ "Dës Installatioun gëtt fir Iech bedriwwen"
      refute Notices.install_notice("de").html =~ "Sie betreiben diese Instanz"

      html = conn |> get("/admin/notice") |> html_response(200)
      assert html =~ "What the provider takes care of"
      refute html =~ "You run this instance"
    end

    test "the demo instance has no notice" do
      System.put_env("DEMO_MODE", "true")
      on_exit(fn -> System.delete_env("DEMO_MODE") end)

      refute Notices.install_notice_enabled?()
    end

    test "public pages stay open for an administrator", %{admin_conn: conn} do
      assert conn |> get("/api") |> response(200)
    end
  end

  describe "terms of use of the operator" do
    setup do
      path = Path.join(System.tmp_dir!(), "terms-#{System.unique_integer([:positive])}.md")
      on_exit(fn -> File.rm(path) end)
      %{path: path}
    end

    defp use_terms(path, text) do
      File.write!(path, text)
      Application.put_env(:keila, Notices, install_notice: false, terms_file: path)
    end

    defp register(conn, extra) do
      post(
        conn,
        Routes.auth_path(conn, :register),
        Map.merge(
          %{
            "user" => %{"email" => "new@example.org", "password" => @password},
            "h-captcha-response" => @valid_hcaptcha
          },
          extra
        )
      )
    end

    test "without a file the registration has no extra step", %{conn: conn} do
      html = conn |> get(Routes.auth_path(conn, :register)) |> html_response(200)

      refute html =~ "data-notice-gate"
      refute html =~ "Terms of use"
      assert html_response(register(conn, %{}), 200) =~ "Check your inbox!"
    end

    test "with a file the form shows the text with the scroll area and the box", %{
      conn: conn,
      path: path
    } do
      use_terms(path, "# Our rules\n\nBe kind.")

      html = conn |> get(Routes.auth_path(conn, :register)) |> html_response(200)

      assert html =~ "Our rules"
      assert html =~ "Be kind."
      assert html =~ ~s(id="terms-text-end")
      assert html =~ ~s(name="terms_ack")
      assert html =~ ~s(name="terms_hash")
      assert html =~ "I have read the terms of use and accept them."
      refute html =~ ~r/<input[^>]*data-notice-ack[^>]*checked/
    end

    test "without the box no account is created", %{conn: conn, path: path} do
      use_terms(path, "Be kind.")
      terms = Notices.terms()

      html = conn |> register(%{"terms_hash" => terms.hash}) |> html_response(400)

      assert html =~ "tick the box to sign up"
      assert html =~ "Be kind."

      assert {:error, _} =
               Keila.Auth.find_user_by_credentials(%{
                 "email" => "new@example.org",
                 "password" => @password
               })

      assert Repo.aggregate(Acknowledgement, :count) == 0
    end

    test "a hash of another text does not count", %{conn: conn, path: path} do
      use_terms(path, "Be kind.")

      html =
        conn |> register(%{"terms_ack" => "true", "terms_hash" => "other"}) |> html_response(400)

      assert html =~ "tick the box to sign up"
    end

    test "the acknowledgement is recorded with the account", %{conn: conn, path: path} do
      use_terms(path, "Be kind.")
      terms = Notices.terms()

      conn = register(conn, %{"terms_ack" => "true", "terms_hash" => terms.hash})

      assert html_response(conn, 200) =~ "Check your inbox!"

      assert {:ok, user} =
               Keila.Auth.find_user_by_credentials(%{
                 "email" => "new@example.org",
                 "password" => @password
               })

      assert ack = Repo.one!(Acknowledgement)
      assert ack.kind == "terms"
      assert ack.version == terms.version
      assert ack.text_hash == terms.hash
      assert ack.user_id == user.id
      assert ack.user_email == "new@example.org"
    end

    test "an empty file is no terms", %{path: path} do
      use_terms(path, "  \n")

      assert Notices.terms() == nil
    end
  end
end
