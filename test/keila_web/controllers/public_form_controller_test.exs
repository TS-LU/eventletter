defmodule KeilaWeb.PublicFormControllerTest do
  use KeilaWeb.ConnCase
  alias Keila.Contacts
  alias Keila.Mailings
  @endpoint KeilaWeb.Endpoint

  describe "limit per visitor" do
    @describetag :public_form_controller

    setup %{conn: conn} do
      previous = Application.get_env(:keila, KeilaWeb.PublicFormController, [])

      Application.put_env(:keila, KeilaWeb.PublicFormController, submits_per_visitor: {2, 60_000})

      on_exit(fn ->
        Application.put_env(:keila, KeilaWeb.PublicFormController, previous)
      end)

      {_conn, project} = with_login_and_project(conn)

      form =
        insert!(:contacts_form,
          project_id: project.id,
          settings: %{captcha_required: false, csrf_disabled: true}
        )

      %{path: Routes.public_form_path(build_conn(), :submit, form.public_key)}
    end

    test "stops further forms of the same visitor only", %{path: path} do
      submit = fn address, email ->
        build_conn()
        |> put_req_header("x-forwarded-for", address)
        |> post(path, %{"contact" => %{"email" => email}})
      end

      assert submit.("192.0.2.1", "a@example.org").status == 200
      assert submit.("192.0.2.1", "b@example.org").status == 200
      conn = submit.("192.0.2.1", "c@example.org")
      assert html_response(conn, 429) =~ "Too many requests"
      refute Keila.Repo.get_by(Contacts.Contact, email: "c@example.org")
      assert submit.("192.0.2.2", "d@example.org").status == 200
    end

    test "does not apply while the address is unknown", %{path: path} do
      for n <- 1..4 do
        conn = post(build_conn(), path, %{"contact" => %{"email" => "n#{n}@example.org"}})
        assert conn.status == 200
      end
    end
  end

  describe "GET /forms/:id" do
    @describetag :public_form_controller
    test "displays configured form", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      {:ok, form} = Contacts.create_empty_form(project.id)

      conn = get(conn, Routes.public_form_path(conn, :show, form.public_key))
      assert html_response(conn, 200) =~ ~r{#{form.name}\s*</h1>}
    end

    test "pre-populates form fields from GET query parameters", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)

      form =
        insert!(:contacts_form,
          project_id: project.id,
          settings: %{captcha_required: false},
          field_settings: [
            %{field: :email, cast: true, required: true},
            %{field: :data, key: "foo", cast: true, type: :string}
          ]
        )

      conn =
        get(
          conn,
          Routes.public_form_path(conn, :show, form.public_key) <>
            "?email=test@example.com&data[foo]=bar"
        )

      response = html_response(conn, 200)
      assert response =~ ~s(value="test@example.com")
      assert response =~ ~s(value="bar")
    end

    test "sanitizes fine print", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)

      form =
        insert!(:contacts_form,
          project_id: project.id,
          settings: %{
            captcha_required: false,
            fine_print:
              ~s{<img src=x onerror="evil()"><a href="javascript:evil()">x</a><a href="https://example.com">Privacy</a>}
          }
        )

      conn = get(conn, Routes.public_form_path(conn, :show, form.public_key))
      response = html_response(conn, 200)
      assert response =~ ~s{<a>x</a><a href="https://example.com">Privacy</a>}
      refute response =~ "evil()"
    end
  end

  describe "POST /forms/:id" do
    @describetag :public_form_controller
    test "submits configured form", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      form = insert!(:contacts_form, project_id: project.id, settings: %{captcha_required: false})
      params = params(:contact, project_id: project.id)
      conn = post(conn, Routes.public_form_path(conn, :show, form.public_key), contact: params)
      assert html_response(conn, 200) =~ ~r{Thank you}
      assert [contact] = Contacts.get_project_contacts(project.id)
      assert contact.email == params["email"]
    end

    test "updates existing contact and marks them as active", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      existing_contact = insert!(:contact, project_id: project.id, status: :unreachable)

      form =
        insert!(:contacts_form,
          project_id: project.id,
          settings: %{captcha_required: false},
          field_settings: [
            %{field: :email, cast: true},
            %{field: :first_name, cast: true}
          ]
        )

      params = params(:contact, project_id: project.id, email: existing_contact.email)
      conn = post(conn, Routes.public_form_path(conn, :show, form.public_key), contact: params)
      assert html_response(conn, 200) =~ ~r{Thank you}
      assert [contact] = Contacts.get_project_contacts(project.id)
      assert contact.id == existing_contact.id
      assert contact.status == :active
      # Eventletter: a stored value is not overwritten by the public form
      assert contact.first_name == existing_contact.first_name
      assert contact.last_name == existing_contact.last_name
    end

    test "ignores submissions with honeypot field", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      form = insert!(:contacts_form, project_id: project.id, settings: %{captcha_required: false})
      params = params(:contact, project_id: project.id)

      conn =
        post(conn, Routes.public_form_path(conn, :show, form.public_key),
          contact: params,
          h: %{foo: "bar"}
        )

      assert html_response(conn, 200) =~ ~r{Thank you}
      assert [] == Contacts.get_project_contacts(project.id)
    end

    test "Requires Captcha and validates fields", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      form = insert!(:contacts_form, project_id: project.id, settings: %{captcha_required: true})
      conn = post(conn, Routes.public_form_path(conn, :show, form.public_key), contact: %{})
      assert html_response(conn, 400) =~ ~r{Please complete the captcha}
      assert html_response(conn, 400) =~ ~r{can&#39;t be blank}
      assert [] == Contacts.get_project_contacts(project.id)
    end

    test "redirects if settings.success_url is set", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)

      form =
        insert!(:contacts_form,
          project_id: project.id,
          settings: %{captcha_required: false, success_url: "https://example.com"}
        )

      params = params(:contact, project_id: project.id)
      conn = post(conn, Routes.public_form_path(conn, :show, form.public_key), contact: params)
      assert redirected_to(conn, 302) == "https://example.com"
    end
  end

  describe "GET /unsubscribe/:project_id/:message_id/:hmac" do
    @describetag :public_form_controller
    # Mail software opens links by itself, so opening one changes nothing
    # (Eventletter).
    for {age, seconds} <- [{"just sent", 0}, {"sent long ago", -86_400}, {"undated", nil}] do
      test "asks for a click and changes nothing when the message is #{age}", %{conn: conn} do
        {conn, project} = with_login_and_project(conn)
        contact = insert!(:contact, project_id: project.id)
        campaign = insert!(:mailings_campaign, project_id: project.id)
        seconds = unquote(seconds)
        sent_at = seconds && DateTime.add(now(), seconds, :second)

        message =
          insert!(:message,
            project: project,
            campaign: campaign,
            contact: contact,
            sent_at: sent_at
          )

        unsubscribe_link = Mailings.get_unsubscribe_link(project.id, message.id)
        html = html_response(get(conn, unsubscribe_link), 200)

        assert html =~ "Please confirm that you want to unsubscribe."
        assert html =~ ~r/<form[^>]*method="post"/
        assert html =~ ~r/<button[^>]*type="submit"/
        refute html =~ "<noscript"
        refute html =~ "submit()"
        assert %{status: :active} = Contacts.get_contact(contact.id)
      end
    end
  end

  describe "GET /unsubscribe with a link that is not valid" do
    @describetag :public_form_controller
    test "returns 404 for a wrong HMAC and for an unknown message", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      contact = insert!(:contact, project_id: project.id)
      campaign = insert!(:mailings_campaign, project_id: project.id)

      message =
        insert!(:message, project: project, campaign: campaign, contact: contact, sent_at: now())

      link = Mailings.get_unsubscribe_link(project.id, message.id)
      wrong = Routes.public_form_path(conn, :unsubscribe, project.id, message.id, "x")

      assert_error_sent 404, fn -> get(conn, wrong) end
      Keila.Repo.delete!(message)
      assert_error_sent 404, fn -> get(conn, link) end
    end
  end

  describe "POST /unsubscribe/:project_id/:message_id/:hmac" do
    @describetag :public_form_controller
    test "unsubscribes contact via POST", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      contact = insert!(:contact, project_id: project.id)
      campaign = insert!(:mailings_campaign, project_id: project.id)

      message =
        insert!(:message, project: project, campaign: campaign, contact: contact, sent_at: now())

      unsubscribe_link = Mailings.get_unsubscribe_link(project.id, message.id)
      conn = post(conn, unsubscribe_link, hmac: "ignored")

      assert html_response(conn, 200) =~ "You have been unsubscribed"
      assert %{status: :unsubscribed} = Contacts.get_contact(contact.id)
    end

    test "returns 404 for unknown messages", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      contact = insert!(:contact, project_id: project.id)
      campaign = insert!(:mailings_campaign, project_id: project.id)

      message =
        insert!(:message, project: project, campaign: campaign, contact: contact, sent_at: now())

      unsubscribe_link = Mailings.get_unsubscribe_link(project.id, message.id)
      Keila.Repo.delete!(message)

      assert_error_sent 404, fn -> post(conn, unsubscribe_link) end
    end

    test "returns 404 for invalid HMACs", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      contact = insert!(:contact, project_id: project.id)
      campaign = insert!(:mailings_campaign, project_id: project.id)

      message =
        insert!(:message, project: project, campaign: campaign, contact: contact, sent_at: now())

      assert_error_sent 404, fn ->
        post(conn, Routes.public_form_path(conn, :unsubscribe, project.id, message.id, "x"))
      end

      assert %{status: :active} = Contacts.get_contact(contact.id)
    end
  end

  defp now() do
    DateTime.utc_now(:second)
  end
end
