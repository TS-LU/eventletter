defmodule KeilaWeb.PlaceholderButtonsTest do
  use KeilaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    # The send dialog has its warnings only when somebody would receive the email
    insert!(:contact, project_id: project.id)

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        subject: "News",
        text_body: "Hello %First name%!",
        settings: %{type: :markdown}
      )

    %{conn: conn, project: project, campaign: campaign}
  end

  test "a campaign offers the placeholders and previews them", context do
    %{conn: conn, project: project, campaign: campaign} = context

    {:ok, lv, html} =
      conn |> get(Routes.campaign_path(conn, :edit, project.id, campaign.id)) |> live()

    for placeholder <- ["%First name%", "%Name%", "%Email%"],
        do: assert(html =~ ~s(data-insert-text="#{placeholder}"))

    assert html =~ "Hello Jane!"

    html = render_hook(lv, "update", %{"campaign" => %{"subject" => "Hello %Frist name%"}})
    assert html =~ "Unknown placeholders: %Frist name%."

    lv |> form("#campaign", campaign: %{subject: "Hi %Name%"}) |> render_submit()
    saved = Keila.Mailings.get_campaign(campaign.id)
    assert saved.subject == "Hi %Name%"
    assert saved.text_body == "Hello %First name%!"
  end

  test "the buttons insert in the language of the interface" do
    html =
      Gettext.with_locale("fr", fn ->
        render_component(&KeilaWeb.PlaceholderButtons.placeholder_buttons/1, %{})
      end)

    for placeholder <- ["%Prénom%", "%Nom complet%", "%E-mail%"],
        do: assert(html =~ ~s(data-insert-text="#{placeholder}"))

    assert html =~ "Insérer un champ personnalisé"
  end

  test "a campaign template offers them as well", context do
    {:ok, template} =
      Keila.ContentTemplates.create_template_from_campaign(context.campaign, "Template")

    path = Routes.content_template_path(context.conn, :edit, context.project.id, template.id)
    html = context.conn |> get(path) |> html_response(200)

    assert html =~ ~s(data-insert-text="%First name%")
    assert html =~ ~r/<input[^>]*data-insert-target/
  end
end
