defmodule KeilaWeb.PublicCampaignControllerTest do
  use KeilaWeb.ConnCase, async: true

  setup do
    group = insert!(:group)
    project = insert!(:project, group: group)
    {:ok, project: project}
  end

  describe "GET /archive/:id" do
    @describetag :public_campaign_controller

    test "returns 404 if public_link_enabled is not true", %{conn: conn, project: project} do
      campaign =
        insert!(:mailings_campaign,
          project_id: project.id,
          public_link_enabled: false,
          text_body: "Hello world!",
          sent_at: DateTime.utc_now(:second)
        )

      assert_error_sent 404, fn ->
        get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key))
      end
    end

    test "returns 404 if campaign doesn't exist", %{conn: conn, project: project} do
      campaign = insert!(:mailings_campaign, project_id: project.id)
      Keila.Mailings.delete_campaign(campaign.id)

      assert_error_sent 404, fn ->
        get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key))
      end
    end

    test "returns 404 if campaign has not been sent", %{conn: conn, project: project} do
      campaign =
        insert!(:mailings_campaign,
          project_id: project.id,
          public_link_enabled: true,
          text_body: "This campaign has not been sent yet",
          settings: %{type: :text},
          sent_at: nil
        )

      assert_error_sent 404, fn ->
        get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key))
      end
    end

    test "renders text content of campaign type is :text", %{conn: conn, project: project} do
      campaign =
        insert!(:mailings_campaign,
          project_id: project.id,
          public_link_enabled: true,
          text_body: "This is a plain text campaign body.",
          settings: %{type: :text},
          sent_at: DateTime.utc_now(:second)
        )

      conn = get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key))
      assert text_response(conn, 200) =~ "This is a plain text campaign body."
    end

    test "renders HTML preview if campaign type is :markdown", %{conn: conn, project: project} do
      campaign =
        insert!(:mailings_campaign,
          project_id: project.id,
          public_link_enabled: true,
          subject: "My Amazing Campaign",
          text_body: "# Hello World\n\nThis is **Markdown** content.",
          settings: %{type: :markdown},
          sent_at: DateTime.utc_now() |> DateTime.truncate(:second)
        )

      conn = get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key))
      assert response = html_response(conn, 200)
      assert response =~ "<title>My Amazing Campaign</title>"
      assert response =~ "<strong>Markdown</strong>"
      assert [csp] = get_resp_header(conn, "content-security-policy")
      assert csp =~ ~r/^sandbox /
    end

    test "greets nobody by name", %{conn: conn, project: project} do
      campaign =
        insert!(:mailings_campaign,
          project_id: project.id,
          public_link_enabled: true,
          subject: "%Vorname%, are you coming?",
          text_body:
            "Hello %Vorname%, welcome\n\nDear {{ contact.first_name | default: \"all\" }}\n\n%E-Mail%{{ contact.email }}",
          settings: %{type: :markdown},
          sent_at: DateTime.utc_now(:second)
        )

      insert!(:contact, project_id: project.id, first_name: "Ada", email: "ada@example.org")

      response =
        conn
        |> get(Routes.public_campaign_path(conn, :show, campaign.public_key))
        |> html_response(200)

      assert response =~ "<title>are you coming?</title>"
      assert response =~ "Hello, welcome"
      assert response =~ "Dear all"
      for text <- ["Jane", "jane.doe", "Ada", "ada@", "%"], do: refute(body(response) =~ text)
    end

    test "returns 404 if there was a rendering error", %{conn: conn, project: project} do
      campaign =
        insert!(:mailings_campaign,
          project_id: project.id,
          public_link_enabled: true,
          text_body: "{{ 1 | divided_by, 0 }}",
          settings: %{
            type: :text
          },
          sent_at: DateTime.utc_now(:second)
        )

      assert_error_sent 404, fn ->
        get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key))
      end
    end
  end

  defp body(html), do: html |> Floki.parse_document!() |> Floki.find("body") |> Floki.text()
end
