defmodule KeilaWeb.ContentTemplateControllerTest do
  use KeilaWeb.ConnCase
  import Phoenix.LiveViewTest

  alias Keila.ContentTemplates
  alias Keila.Mailings
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    %{conn: conn, project: project}
  end

  test "create a template, edit it and create a campaign from it", %{
    conn: conn,
    project: project
  } do
    assert html_response(get(conn, Routes.content_template_path(conn, :index, project.id)), 200) =~
             "No templates yet."

    assert html_response(get(conn, Routes.content_template_path(conn, :new, project.id)), 200) =~
             "New campaign template"

    conn =
      post(conn, Routes.content_template_path(conn, :create, project.id),
        content_template: %{name: "New year", subject: "Happy new year", type: "markdown"}
      )

    [template] = ContentTemplates.list_project_templates(project.id)

    assert redirected_to(conn) ==
             Routes.content_template_path(conn, :edit, project.id, template.id)

    conn = get(recycle(conn), Routes.content_template_path(conn, :edit, project.id, template.id))
    {:ok, lv, html} = live(conn)
    assert html =~ "Edit campaign template"

    lv
    |> element("#campaign")
    |> render_submit(%{
      campaign: %{subject: "Happy new year [YEAR]", text_body: "Dear members"},
      content_template: %{name: "New year gathering", description: "Every January"}
    })

    assert_redirect(lv, Routes.content_template_path(conn, :index, project.id), 5)

    template = ContentTemplates.get_project_template(project.id, template.id)
    assert template.name == "New year gathering"
    assert template.description == "Every January"
    assert template.payload["subject"] == "Happy new year [YEAR]"
    assert template.payload["text_body"] == "Dear members"

    conn =
      post(
        recycle(conn),
        Routes.content_template_path(conn, :create_campaign, project.id, template.id)
      )

    [campaign] = Mailings.get_project_campaigns(project.id)
    assert redirected_to(conn) == Routes.campaign_path(conn, :edit, project.id, campaign.id)
    assert campaign.subject == "Happy new year [YEAR]"
    assert campaign.text_body == "Dear members"
  end

  test "save a campaign as template from the campaign editor", %{conn: conn, project: project} do
    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        subject: "Committee",
        settings: %{type: :mjml},
        mjml_body: "<mjml><mj-body></mj-body></mjml>"
      )

    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, html} = live(conn)
    assert html =~ "Save as template"

    assert has_element?(lv, "button[form=campaign][name=save_as][value=template][type=submit]")

    render_submit(lv, "save", %{
      "save_as" => "template",
      "campaign" => %{
        "subject" => "Committee [DATE]",
        "mjml_body" => "<mjml><mj-body><mj-section/></mj-body></mjml>"
      }
    })

    [template] = ContentTemplates.list_project_templates(project.id)
    assert template.name == "Committee [DATE]"
    assert template.payload["subject"] == "Committee [DATE]"
    assert template.payload["mjml_body"] == "<mjml><mj-body><mj-section/></mj-body></mjml>"

    assert_redirect(
      lv,
      Routes.content_template_path(conn, :edit, project.id, template.id),
      5
    )

    assert Mailings.get_campaign(campaign.id).subject == "Committee"
    assert Mailings.get_campaign(campaign.id).mjml_body == "<mjml><mj-body></mj-body></mjml>"
  end

  test "a visual campaign keeps its editor in the template", %{conn: conn, project: project} do
    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        data: %{"editor" => "visual"},
        settings: %{type: :mjml},
        mjml_body: KeilaWeb.VisualEditor.starter_body()
      )

    {:ok, template} = ContentTemplates.create_template_from_campaign(campaign, "Visual")
    conn = get(conn, Routes.content_template_path(conn, :edit, project.id, template.id))
    {:ok, lv, _html} = live(conn)
    assert has_element?(lv, "[phx-hook=VisualMjmlEditor]")
  end

  test "duplicate and delete", %{conn: conn, project: project} do
    {:ok, template} = ContentTemplates.create_template(project.id, %{"name" => "Board"})

    conn = post(conn, Routes.content_template_path(conn, :duplicate, project.id, template.id))

    assert [%{name: "Board"}, %{name: "Board (copy)"}] =
             ContentTemplates.list_project_templates(project.id)

    conn =
      delete(recycle(conn), Routes.content_template_path(conn, :delete, project.id, template.id))

    assert redirected_to(conn) == Routes.content_template_path(conn, :index, project.id)
    assert [%{name: "Board (copy)"}] = ContentTemplates.list_project_templates(project.id)
  end

  test "templates of other projects are not found", %{conn: conn, project: project} do
    other = insert!(:project, group_id: project.group_id)
    {:ok, template} = ContentTemplates.create_template(other.id, %{"name" => "Foreign"})

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.content_template_path(conn, :edit, project.id, template.id))
    end
  end

  test "upload, download and remove a file in the template editor", %{
    conn: conn,
    project: project
  } do
    {:ok, template} = ContentTemplates.create_template(project.id, %{"name" => "With file"})

    conn = get(conn, Routes.content_template_path(conn, :edit, project.id, template.id))
    {:ok, lv, _html} = live(conn)

    upload =
      file_input(lv, "#template-file-form", :file, [
        %{name: "agenda.pdf", content: "%PDF-1.4 agenda", type: "application/pdf"}
      ])

    render_upload(upload, "agenda.pdf")
    assert render(lv) =~ "agenda.pdf"

    [file] = Keila.ContentTemplates.Files.list(template)

    download =
      get(
        recycle(conn),
        Routes.content_template_path(conn, :file, project.id, template.id, file.id)
      )

    assert response(download, 200) == "%PDF-1.4 agenda"

    lv |> element("button[phx-click=remove-file]") |> render_click()
    assert Keila.ContentTemplates.Files.list(template) == []
  end

  test "create templates from drafts on the screen", %{conn: conn, project: project} do
    {:ok, draft} =
      Mailings.create_campaign(project.id, %{subject: "TEMPLATE Board", settings: %{type: :text}})

    html =
      conn
      |> get(Routes.content_template_path(conn, :drafts, project.id, prefix: "TEMPLATE"))
      |> html_response(200)

    assert html =~ "TEMPLATE Board"

    conn =
      post(recycle(conn), Routes.content_template_path(conn, :convert_drafts, project.id),
        campaign_ids: [draft.id],
        prefix: "TEMPLATE",
        delete: "true"
      )

    assert redirected_to(conn) == Routes.content_template_path(conn, :index, project.id)
    assert [%{name: "Board"}] = ContentTemplates.list_project_templates(project.id)
    refute Mailings.get_campaign(draft.id)
  end

  test "the send dialog warns about placeholders left in the campaign", %{
    conn: conn,
    project: project
  } do
    sender = build(:mailings_sender, project_id: project.id)

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender: sender,
        subject: "Meeting [DATE]"
      )

    _contact = insert!(:contact, project_id: project.id)

    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, html} = live(conn)
    assert html =~ "Still contains placeholders: [DATE]"

    html = lv |> element("#campaign") |> render_change(%{campaign: %{subject: "Meeting 3 May"}})
    refute html =~ "Still contains placeholders"
  end
end
