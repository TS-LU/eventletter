defmodule KeilaWeb.ProjectSettingsControllerTest do
  use KeilaWeb.ConnCase

  alias Keila.ProjectSettings
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {u1, u2} = with_seed()
    {conn, project} = with_login_and_project(conn, user: u1)
    %{conn: conn, project: project, other_user: u2}
  end

  test "the start page leads to the general tab", %{conn: conn, project: project} do
    conn = get(conn, Routes.project_settings_path(conn, :index, project.id))
    assert redirected_to(conn) == Routes.project_settings_path(conn, :show, project.id, "general")
  end

  test "the general tab links the pages of the settings", %{conn: conn, project: project} do
    body =
      html_response(
        get(conn, Routes.project_settings_path(conn, :show, project.id, "general")),
        200
      )

    assert body =~ Routes.project_path(conn, :edit, project.id)
    assert body =~ Routes.theme_path(conn, :edit, project.id)
    assert body =~ Routes.sender_path(conn, :index, project.id)
    assert body =~ ~s(aria-current="page")
  end

  test "the privacy tab saves who is responsible and the purposes", %{
    conn: conn,
    project: project
  } do
    show = Routes.project_settings_path(conn, :show, project.id, "privacy")
    body = conn |> get(show) |> html_response(200)
    assert body =~ "Still missing:"
    assert body =~ "settings[organisation_purposes][]"

    conn =
      put(conn, Routes.project_settings_path(conn, :update, project.id, "privacy"), %{
        "settings" => %{
          "data_controller" => "Example Club",
          "data_controller_address" => "1 Main Street",
          "data_controller_email" => "privacy@example.org",
          "supervisory_authority" => "Example Authority",
          "organisation_purposes" => ["none"]
        }
      })

    assert redirected_to(conn) == show
    assert Keila.Privacy.ready?(project.id)

    settings = ProjectSettings.get_or_new(project.id)
    assert settings.organisation_purposes == []
    assert settings.purpose_set_at

    body = conn |> recycle() |> get(show) |> html_response(200)
    assert body =~ "Complete: the registration of events can open."
    assert body =~ "Purpose of the organisation: not answered"
  end

  test "an invalid email address is not saved", %{conn: conn, project: project} do
    conn =
      put(conn, Routes.project_settings_path(conn, :update, project.id, "privacy"), %{
        "settings" => %{"data_controller_email" => "not an address"}
      })

    assert html_response(conn, 400)
    refute Keila.Privacy.ready?(project.id)
  end

  test "an unknown tab shows the general tab", %{conn: conn, project: project} do
    conn = get(conn, Routes.project_settings_path(conn, :show, project.id, "nope"))
    assert redirected_to(conn) == Routes.project_settings_path(conn, :show, project.id, "general")
  end

  test "the texts are saved and shown again", %{conn: conn, project: project} do
    conn =
      put(conn, Routes.project_settings_path(conn, :update, project.id, "texts"), %{
        "settings" => %{
          "language" => "lb",
          "footer_text" => "Du kriss dës E-Mail.",
          "signature" => "Beschte Gruss\nDe Comité"
        }
      })

    assert redirected_to(conn) == Routes.project_settings_path(conn, :show, project.id, "texts")

    settings = ProjectSettings.get_or_new(project.id)
    assert settings.language == "lb"
    assert settings.signature == "Beschte Gruss\nDe Comité"

    body =
      html_response(
        get(recycle(conn), Routes.project_settings_path(conn, :show, project.id, "texts")),
        200
      )

    assert body =~ "Du kriss dës E-Mail."
    assert body =~ "Beschte Gruss"
  end

  test "an unknown language is rejected", %{conn: conn, project: project} do
    conn =
      put(conn, Routes.project_settings_path(conn, :update, project.id, "texts"), %{
        "settings" => %{"language" => "xx"}
      })

    assert html_response(conn, 400)
    assert ProjectSettings.get_or_new(project.id).language == nil
  end

  test "the settings need a login", %{project: project} do
    conn =
      get(build_conn(), Routes.project_settings_path(build_conn(), :show, project.id, "texts"))

    assert redirected_to(conn) =~ "/auth/login"
  end

  test "the settings of another project are not found", %{conn: conn, other_user: other_user} do
    {_conn2, other} = with_login_and_project(build_conn(), user: other_user)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.project_settings_path(conn, :show, other.id, "texts"))
    end

    assert_raise KeilaWeb.NotFoundError, fn ->
      put(conn, Routes.project_settings_path(conn, :update, other.id, "texts"), %{
        "settings" => %{"language" => "de"}
      })
    end

    assert Keila.ProjectSettings.get_or_new(other.id).language == nil
  end

  test "empty fields mean the default" do
    changeset =
      ProjectSettings.change(%ProjectSettings.Settings{}, %{
        "language" => "",
        "signature" => "  ",
        "footer_text" => ""
      })

    assert changeset.valid?
    assert Ecto.Changeset.apply_changes(changeset).language == nil
    assert Ecto.Changeset.apply_changes(changeset).signature == nil
  end

  describe "tab sending" do
    test "the default sender and layout are saved", %{conn: conn, project: project} do
      sender = insert!(:mailings_sender, project_id: project.id)
      template = insert!(:template, project_id: project.id)

      conn =
        put(conn, Routes.project_settings_path(conn, :update, project.id, "sending"), %{
          "settings" => %{
            "default_sender_id" => sender.id,
            "default_template_id" => template.id
          }
        })

      assert redirected_to(conn) ==
               Routes.project_settings_path(conn, :show, project.id, "sending")

      settings = ProjectSettings.get_or_new(project.id)
      assert settings.default_sender_id == sender.id
      assert settings.default_template_id == template.id

      body =
        conn
        |> recycle()
        |> get(Routes.project_settings_path(conn, :show, project.id, "sending"))
        |> html_response(200)

      assert body =~ sender.name
    end

    test "a sender of another project is refused", %{
      conn: conn,
      project: project,
      other_user: other_user
    } do
      {_conn, other} = with_login_and_project(build_conn(), user: other_user)
      foreign = insert!(:mailings_sender, project_id: other.id)

      conn =
        put(conn, Routes.project_settings_path(conn, :update, project.id, "sending"), %{
          "settings" => %{"default_sender_id" => foreign.id}
        })

      assert html_response(conn, 400)
      assert ProjectSettings.get_or_new(project.id).default_sender_id == nil
    end

    test "an empty choice removes the default", %{conn: conn, project: project} do
      sender = insert!(:mailings_sender, project_id: project.id)
      {:ok, _} = ProjectSettings.update(project.id, %{"default_sender_id" => sender.id})

      conn =
        put(conn, Routes.project_settings_path(conn, :update, project.id, "sending"), %{
          "settings" => %{"default_sender_id" => ""}
        })

      assert redirected_to(conn)
      assert ProjectSettings.get_or_new(project.id).default_sender_id == nil
    end

    test "the first campaign starts with the default sender and layout", %{
      conn: conn,
      project: project
    } do
      sender = insert!(:mailings_sender, project_id: project.id)
      template = insert!(:template, project_id: project.id)

      {:ok, _} =
        ProjectSettings.update(project.id, %{
          "default_sender_id" => sender.id,
          "default_template_id" => template.id
        })

      body = conn |> get(Routes.campaign_path(conn, :new, project.id)) |> html_response(200)
      assert selected?(body, sender.id)
      assert selected?(body, template.id)
    end
  end

  describe "tab appointments" do
    test "time zone and language are saved", %{conn: conn, project: project} do
      conn =
        put(conn, Routes.project_settings_path(conn, :update, project.id, "appointments"), %{
          "settings" => %{"time_zone" => "Europe/Berlin", "appointment_language" => "lb"}
        })

      assert redirected_to(conn)
      settings = ProjectSettings.get_or_new(project.id)
      assert settings.time_zone == "Europe/Berlin"
      assert settings.appointment_language == "lb"
    end

    test "an unknown time zone is refused", %{conn: conn, project: project} do
      conn =
        put(conn, Routes.project_settings_path(conn, :update, project.id, "appointments"), %{
          "settings" => %{"time_zone" => "Mars/Olympus"}
        })

      assert html_response(conn, 400)
      assert ProjectSettings.get_or_new(project.id).time_zone == nil
    end

    test "new events and polls start with the values", %{conn: conn, project: project} do
      {:ok, _} =
        ProjectSettings.update(project.id, %{
          "time_zone" => "Europe/Berlin",
          "appointment_language" => "fr"
        })

      assert %{time_zone: "Europe/Berlin", language: "fr"} =
               Keila.Polls.new_poll(project.id)

      body = conn |> get(Routes.event_path(conn, :new, project.id)) |> html_response(200)
      assert selected?(body, "Europe/Berlin")
      assert selected?(body, "fr")
    end

    test "the language of appointments follows the texts when not set", %{project: project} do
      {:ok, _} = ProjectSettings.update(project.id, %{"language" => "lb"})
      assert ProjectSettings.appointment_defaults(project.id).language == "lb"
    end
  end

  defp selected?(body, value) do
    Regex.match?(
      ~r/<option[^>]*value="#{Regex.escape(value)}"[^>]*selected|<option[^>]*selected[^>]*value="#{Regex.escape(value)}"/,
      body
    )
  end

  test "only administrators change the level of exports", %{other_user: other_user} do
    Keila.ExportHelpers.instance_exports("full")
    {conn, project} = with_login_and_project(build_conn(), user: other_user)

    conn =
      put(conn, Routes.project_settings_path(conn, :update, project.id, "data"), %{
        "settings" => %{"trash_days" => "7", "export_level" => "off"}
      })

    assert redirected_to(conn) == Routes.project_settings_path(conn, :show, project.id, "data")
    settings = ProjectSettings.get_or_new(project.id)
    assert settings.trash_days == 7
    assert settings.export_level == nil
  end

  test "allowing more needs a confirmation and is logged", %{conn: conn, project: project} do
    Keila.ExportHelpers.instance_exports("full")
    {:ok, _} = ProjectSettings.update(project.id, %{"export_level" => "summary"})
    path = Routes.project_settings_path(conn, :update, project.id, "data")

    refused = put(conn, path, %{"settings" => %{"export_level" => "full"}})
    assert html_response(refused, 400)
    assert Keila.Exports.level(project.id) == :summary

    put(conn, path, %{"settings" => %{"export_level" => "full", "confirm_loosen" => "true"}})
    assert Keila.Exports.level(project.id) == :full

    assert [%{action: "level", old_level: "summary", new_level: "full"}] =
             Keila.Exports.list_log(project.id)

    show = Routes.project_settings_path(conn, :show, project.id, "data")
    assert html_response(get(conn, show), 200) =~ "export-log-title"
  end

  test "the period for the answers of polls", %{conn: conn, project: project} do
    show = Routes.project_settings_path(conn, :show, project.id, "data")
    path = Routes.project_settings_path(conn, :update, project.id, "data")
    save = &put(conn, path, %{"settings" => %{"poll_retention_months" => &1}})
    period = fn -> ProjectSettings.get_or_new(project.id).poll_retention_months end
    missing = ~s(id="poll-retention-missing")

    save.("6")
    assert period.() == 6
    refute conn |> get(show) |> html_response(200) =~ missing

    for invalid <- ["0", "121", "-1"] do
      assert html_response(save.(invalid), 400)
      assert period.() == 6
    end

    save.("")
    assert period.() == nil
    assert conn |> get(show) |> html_response(200) =~ missing
  end

  describe "names and answers for AI assistants (ADR 0043)" do
    setup %{conn: conn, project: project} do
      old = Application.get_env(:keila, Keila.Mcp, [])
      on_exit(fn -> Application.put_env(:keila, Keila.Mcp, old) end)
      Application.put_env(:keila, Keila.Mcp, enabled: true, personal_data: true)

      %{
        show: Routes.project_settings_path(conn, :show, project.id, "privacy"),
        update: Routes.project_settings_path(conn, :update, project.id, "privacy")
      }
    end

    defp answer_purposes(purposes) do
      for %{id: id} <- Keila.Repo.all(Keila.Projects.Project),
          do: {:ok, _} = Keila.Privacy.save(id, %{"organisation_purposes" => purposes}, nil)
    end

    test "can be switched on and off", %{conn: conn, project: project} = context do
      answer_purposes(["none"])
      body = conn |> get(context.show) |> html_response(200)
      assert body =~ "assistant[business_account]"

      put(conn, context.update, %{"assistant" => %{"provider" => "Example AI Ltd"}})
      refute Keila.Mcp.PersonalData.switched_on?(project.id)

      params = Map.new(Keila.Mcp.PersonalData.confirmations(), &{&1, "true"})
      params = Map.put(params, "provider", "Example AI Ltd")
      put(conn, context.update, %{"assistant" => params})
      assert Keila.Mcp.PersonalData.switched_on?(project.id)
      body = conn |> get(context.show) |> html_response(200)
      assert body =~ "Switched on for Example AI Ltd"
      assert body =~ "switched on for Example AI Ltd, all points confirmed"

      key_page = Routes.api_key_path(conn, :new, project.id)
      assert conn |> get(key_page) |> html_response(200) =~ "An assistant with this key"

      put(conn, context.update, %{"assistant" => %{"on" => "false"}})
      refute Keila.Mcp.PersonalData.switched_on?(project.id)
      refute conn |> get(key_page) |> html_response(200) =~ "An assistant with this key"
    end

    test "is not offered with an open question or without the operator", context do
      body = context.conn |> get(context.show) |> html_response(200)
      assert body =~ "Not available because the question"
      refute body =~ "assistant[business_account]"

      answer_purposes(["none"])
      Application.put_env(:keila, Keila.Mcp, enabled: true)
      body = context.conn |> get(context.show) |> html_response(200)
      assert body =~ "does not allow more"
      refute body =~ "assistant[business_account]"

      Application.put_env(:keila, Keila.Mcp, enabled: false)
      refute context.conn |> get(context.show) |> html_response(200) =~ ~s(id="assistants")
    end
  end
end
