defmodule KeilaWeb.DemoPlugTest do
  use KeilaWeb.ConnCase
  import Swoosh.TestAssertions
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    on_exit(fn -> System.delete_env("DEMO_MODE") end)
    %{conn: conn, project: project}
  end

  test "nothing is locked and there is no banner without DEMO_MODE", %{
    conn: conn,
    project: project
  } do
    body = html_response(get(conn, Routes.api_key_path(conn, :index, project.id)), 200)
    refute body =~ "data-demo-banner"
  end

  test "locked pages lead back with a message", %{conn: conn, project: project} do
    System.put_env("DEMO_MODE", "true")

    conn1 = get(conn, Routes.api_key_path(conn, :index, project.id))
    assert redirected_to(conn1) == "/projects/#{project.id}"
    assert Phoenix.Flash.get(conn1.assigns.flash, :error) =~ "Locked in the demo"

    conn2 =
      put(conn, Routes.account_path(conn, :post_edit), %{"user" => %{"email" => "x@example.org"}})

    assert redirected_to(conn2) == "/account"

    conn3 = get(conn, Routes.contact_path(conn, :export, project.id))
    assert redirected_to(conn3) == "/projects/#{project.id}"
  end

  test "the normal pages work and show the banner", %{conn: conn, project: project} do
    System.put_env("DEMO_MODE", "true")

    body =
      html_response(
        get(conn, Routes.project_settings_path(conn, :show, project.id, "general")),
        200
      )

    assert body =~ "data-demo-banner"
    assert body =~ "no email is sent"
    refute body =~ "the password"
  end

  test "the list of projects offers no new project", %{conn: conn} do
    new_project = Routes.project_path(conn, :new)
    assert html_response(get(conn, Routes.project_path(conn, :index)), 200) =~ new_project

    System.put_env("DEMO_MODE", "true")
    refute html_response(get(conn, Routes.project_path(conn, :index)), 200) =~ new_project
  end

  test "the sign-in form is filled in only in the demo" do
    System.put_env("DEMO_LOGIN_EMAIL", "demo@example.org")
    System.put_env("DEMO_LOGIN_PASSWORD", "open sesame")

    on_exit(fn ->
      System.delete_env("DEMO_LOGIN_EMAIL")
      System.delete_env("DEMO_LOGIN_PASSWORD")
    end)

    path = Routes.auth_path(build_conn(), :login)
    body = html_response(get(build_conn(), path), 200)
    refute body =~ "demo@example.org"
    refute body =~ "open sesame"

    System.put_env("DEMO_MODE", "true")
    body = html_response(get(build_conn(), path), 200)
    assert body =~ ~s(value="demo@example.org")
    assert body =~ ~s(value="open sesame")
  end

  test "staying signed in is only preselected outside the demo" do
    path = Routes.auth_path(build_conn(), :login)
    checked = ~r/name="user\[remember\]"[^>]*\schecked/

    assert html_response(get(build_conn(), path), 200) =~ checked

    System.put_env("DEMO_MODE", "true")
    refute html_response(get(build_conn(), path), 200) =~ checked
  end

  test "the sign-in page shows the demo login", %{} do
    System.put_env("DEMO_MODE", "true")
    System.put_env("DEMO_LOGIN_EMAIL", "demo@example.org")
    System.put_env("DEMO_LOGIN_PASSWORD", "open sesame")

    on_exit(fn ->
      System.delete_env("DEMO_LOGIN_EMAIL")
      System.delete_env("DEMO_LOGIN_PASSWORD")
    end)

    body = html_response(get(build_conn(), Routes.auth_path(build_conn(), :login)), 200)
    assert body =~ "demo@example.org"
    assert body =~ "open sesame"
  end

  test "wrong passwords do not lock the public demo login", %{} do
    System.put_env("DEMO_MODE", "true")
    System.put_env("DEMO_LOGIN_EMAIL", "demo@example.org")
    System.put_env("DEMO_LOGIN_PASSWORD", "open sesame")

    on_exit(fn ->
      System.delete_env("DEMO_LOGIN_EMAIL")
      System.delete_env("DEMO_LOGIN_PASSWORD")
    end)

    params = %{"email" => " Demo@Example.org ", "password" => "wrong"}

    for _ <- 1..6 do
      assert {:error, _} = KeilaWeb.LoginBrake.sign_in(build_conn(), params)
    end

    other = %{"email" => "other@example.org", "password" => "wrong"}
    for _ <- 1..5, do: KeilaWeb.LoginBrake.sign_in(build_conn(), other)
    assert {:locked, _} = KeilaWeb.LoginBrake.sign_in(build_conn(), other)
  end

  describe "Keila.Mailer" do
    test "delivers normally" do
      email =
        Swoosh.Email.new(
          to: "a@example.org",
          from: "b@example.org",
          subject: "Hi",
          text_body: "x"
        )

      assert {:ok, _} = Keila.Mailer.deliver(email)
      assert_email_sent(subject: "Hi")
    end

    test "delivers nothing in the demo, whichever function is used" do
      System.put_env("DEMO_MODE", "true")

      email =
        Swoosh.Email.new(
          to: "a@example.org",
          from: "b@example.org",
          subject: "Hi",
          text_body: "x"
        )

      assert {:ok, %{id: "demo-" <> _}} = Keila.Mailer.deliver(email)
      assert %{id: "demo-" <> _} = Keila.Mailer.deliver!(email, [])
      assert {:ok, _} = Keila.Mailer.deliver(email, adapter: Swoosh.Adapters.Test)
      assert_no_email_sent()
    end
  end
end
