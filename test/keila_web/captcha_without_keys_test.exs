defmodule KeilaWeb.CaptchaWithoutKeysTest do
  use KeilaWeb.ConnCase, async: false
  use Oban.Testing, repo: Keila.Repo

  alias Keila.{Auth, Contacts}

  setup do
    previous = Application.get_env(:keila, KeilaWeb.Captcha)
    Application.put_env(:keila, KeilaWeb.Captcha, [])
    on_exit(fn -> Application.put_env(:keila, KeilaWeb.Captcha, previous) end)
    :ok
  end

  defp refute_captcha(html) do
    refute html =~ "h-captcha"
    refute html =~ "frc-captcha"
    refute html =~ "hcaptcha.com"
  end

  test "one key alone does not switch the captcha on" do
    for config <- [[site_key: "site", provider: :hcaptcha], [secret_key: "secret"]] do
      Application.put_env(:keila, KeilaWeb.Captcha, config)
      refute KeilaWeb.Captcha.enabled?()
      assert KeilaWeb.Captcha.captcha_tag() == []
    end
  end

  test "a password reset needs no captcha", %{conn: conn} do
    conn = get(conn, Routes.auth_path(conn, :reset))
    refute_captcha(html_response(conn, 200))

    insert!(:group)
    user = insert!(:activated_user)
    conn = post(conn, Routes.auth_path(conn, :post_reset), %{user: %{email: user.email}})

    assert html_response(conn, 200)
    assert_enqueued(worker: Keila.Auth.SystemMailerWorker)
  end

  test "registration needs no captcha", %{conn: conn} do
    insert!(:group)

    conn = get(conn, Routes.auth_path(conn, :register))
    refute_captcha(html_response(conn, 200))

    params = %{user: %{email: "new@example.org", password: "a-long-test-password"}}
    conn = post(conn, Routes.auth_path(conn, :post_register), params)

    assert html_response(conn, 200)
    assert Auth.find_user_by_email("new@example.org")
  end

  test "a public form that asks for a captcha accepts a sign-up without one", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    form =
      insert!(:contacts_form, project_id: project.id, settings: %{captcha_required: true})

    conn = get(conn, Routes.public_form_path(conn, :show, form.public_key))
    refute_captcha(html_response(conn, 200))

    params = %{contact: %{email: "guest@example.org"}}
    conn = post(conn, Routes.public_form_path(conn, :submit, form.public_key), params)

    assert html_response(conn, 200)
    assert [contact] = Contacts.get_project_contacts(project.id)
    assert contact.email == "guest@example.org"

    # Nobody solved a captcha, so the history does not say so
    assert [event] = Keila.Tracking.get_contact_events(contact.id)
    refute event.data["captcha"]
  end
end
