defmodule KeilaWeb.PublicFormExistingContactTest do
  use KeilaWeb.ConnCase

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))

    contact =
      insert!(:contact,
        project_id: project.id,
        first_name: "Original",
        last_name: nil,
        data: %{"city" => "Ettelbruck"}
      )

    {:ok, form} =
      Keila.Contacts.create_form(project.id, %{
        "name" => "Signup",
        "settings" => %{
          "captcha_required" => false,
          "success_url" => "https://example.com/?n={{ contact.first_name }}"
        },
        "field_settings" => [
          %{"field" => "email", "required" => true, "cast" => true},
          %{"field" => "first_name", "cast" => true},
          %{"field" => "last_name", "cast" => true},
          %{"field" => "data", "key" => "city", "type" => "string", "cast" => true}
        ]
      })

    %{contact: contact, form: form}
  end

  test "a submission fills only empty fields", %{conn: conn, contact: contact, form: form} do
    conn =
      post(conn, "/forms/#{form.public_key}", %{
        "contact" => %{
          "email" => contact.email,
          "first_name" => "Changed",
          "last_name" => "Added",
          "data" => %{"city" => "Elsewhere"}
        }
      })

    assert redirected_to(conn) == "https://example.com/?n=Changed"
    reloaded = Keila.Repo.reload!(contact)
    assert reloaded.first_name == "Original"
    assert reloaded.last_name == "Added"
    assert reloaded.data["city"] == "Ettelbruck"
  end

  test "somebody who unsubscribed stays unsubscribed", %{
    conn: conn,
    contact: contact,
    form: form
  } do
    Keila.Contacts.update_contact_status(contact.id, :unsubscribed)

    post(conn, "/forms/#{form.public_key}", %{"contact" => %{"email" => contact.email}})

    assert Keila.Repo.reload!(contact).status == :unsubscribed
  end

  test "the redirect does not reveal stored values", %{conn: conn, contact: contact, form: form} do
    conn = post(conn, "/forms/#{form.public_key}", %{"contact" => %{"email" => contact.email}})

    refute redirected_to(conn) =~ "Original"
  end
end
