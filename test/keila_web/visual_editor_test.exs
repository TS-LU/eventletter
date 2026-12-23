defmodule KeilaWeb.VisualEditorTest do
  use KeilaWeb.ConnCase, async: true
  alias Keila.Mailings
  alias KeilaWeb.VisualEditor

  describe "mode/2" do
    test "only campaigns made with the visual editor open in it" do
      visual = %{data: %{"editor" => "visual"}, settings: %{type: :mjml}}
      by_hand = %{data: %{}, settings: %{type: :mjml}}
      other_type = %{data: %{"editor" => "visual"}, settings: %{type: :markdown}}

      assert VisualEditor.mode(visual) == :visual_and_code
      assert VisualEditor.mode(by_hand) == nil
      assert VisualEditor.mode(%{data: nil, settings: %{type: :mjml}}) == nil
      assert VisualEditor.mode(other_type) == nil
    end
  end

  describe "put_new_campaign_params/1" do
    test "makes an MJML campaign marked as visual" do
      params =
        VisualEditor.put_new_campaign_params(%{
          "subject" => "Club news",
          "template_id" => "nmt_1",
          "settings" => %{"type" => "visual"}
        })

      assert params["settings"]["type"] == "mjml"
      assert params["data"] == %{"editor" => "visual"}
      assert params["template_id"] == nil
      assert params["mjml_body"] =~ "<mj-text"
    end

    test "keeps the data entered in the form" do
      for {data, expected} <- [
            {"", %{"editor" => "visual"}},
            {~s({"club": "x"}), %{"club" => "x", "editor" => "visual"}},
            {%{"club" => "x"}, %{"club" => "x", "editor" => "visual"}},
            {"not json", "not json"}
          ] do
        params =
          VisualEditor.put_new_campaign_params(%{
            "settings" => %{"type" => "visual"},
            "data" => data
          })

        assert params["data"] == expected
      end
    end

    test "leaves other types alone" do
      params = %{"settings" => %{"type" => "mjml"}, "mjml_body" => "<mjml></mjml>"}
      assert VisualEditor.put_new_campaign_params(params) == params
    end

    test "the first section is in the language of the interface" do
      Gettext.with_locale(KeilaWeb.Gettext.Backend, "de", fn ->
        assert VisualEditor.starter_body() =~ "Schreib hier deinen Text."
      end)
    end
  end

  describe "club/1" do
    test "takes colours and fonts from the instance theme" do
      club = VisualEditor.club(nil)

      assert club.accent =~ ~r/^#[0-9a-f]{6}$/i
      assert club.accent_text =~ ~r/^#[0-9a-f]{6}$/i
      refute club.heading_font =~ "\""
      refute club.body_font =~ "\""
    end

    test "the starter body uses the colours and fonts of the theme" do
      club = %{
        name: "Example Club",
        logo: "https://example.org/theme/logo",
        accent: "#aa3300",
        accent_dark: "#771100",
        accent_text: "#ffffff",
        heading_font: "Georgia, serif",
        body_font: "'Open Sans', sans-serif"
      }

      body = VisualEditor.starter_body(club)

      assert body =~ ~s(<mj-all font-family="&#39;Open Sans&#39;, sans-serif" />)
      assert body =~ ~s(<mj-button background-color="#aa3300" color="#ffffff" />)
      assert body =~ ~s(color="#771100")
      assert body =~ ~s(<mj-image src="https://example.org/theme/logo" alt="Example Club")
      assert {:ok, _} = Mjml.to_html(body)
    end

    test "without a logo the starter body has no logo section" do
      refute VisualEditor.starter_body(%{VisualEditor.club(nil) | logo: nil}) =~ "<mj-image"
    end

    test "a new campaign starts with the language, footer and signature of the project" do
      club = %{
        VisualEditor.club(nil)
        | language: "lb",
          signature: "Beschte Gruss\nDe Comité",
          footer_text: "Eis Fousszeil"
      }

      body = VisualEditor.starter_body(club)

      assert body =~ "Eis Fousszeil"
      assert body =~ "Ofmellen"
      assert body =~ "Moien {{ contact.first_name }}"
      assert body =~ "Schreift hei Ären Text."
      assert body =~ "Beschte Gruss<br/>De Comité"
      assert {:ok, _} = Mjml.to_html(body)
    end

    test "without a footer text the standard text comes in the language of the project" do
      club = %{VisualEditor.club(nil) | language: "lb"}

      assert VisualEditor.starter_body(club) =~
               "Dir kritt dës E-Mail, well Dir Iech ugemellt hutt."
    end

    test "the club settings are valid JSON" do
      assert {:ok, %{"accent" => _, "logo" => _}} =
               nil |> VisualEditor.club_json() |> Jason.decode()
    end
  end

  describe "prepare_for_render/1" do
    test "a body from the editor is not changed" do
      body = VisualEditor.starter_body()
      assert VisualEditor.prepare_for_render(body) == body
    end

    test "the footer text exists in Luxembourgish" do
      body =
        Gettext.with_locale(KeilaWeb.Gettext.Backend, "lb", fn -> VisualEditor.starter_body() end)

      assert body =~ "Dir kritt dës E-Mail, well Dir Iech ugemellt hutt."
      assert body =~ "Ofmellen"
    end

    test "adds an unsubscribe footer when the body has none" do
      body = "<mjml><mj-head></mj-head><mj-body><mj-section></mj-section></mj-body></mjml>"
      prepared = VisualEditor.prepare_for_render(body)

      assert prepared =~ "{{ unsubscribe_link }}"
      assert prepared =~ VisualEditor.footer_class()
      assert String.ends_with?(String.trim(prepared), "</mj-body></mjml>")
    end

    test "sets a font that needs no download when the body sets none" do
      for body <- [
            "<mjml><mj-body></mj-body></mjml>",
            "<mjml><mj-head></mj-head><mj-body></mj-body></mjml>",
            "<mjml><mj-head><mj-attributes></mj-attributes></mj-head><mj-body></mj-body></mjml>"
          ] do
        assert VisualEditor.prepare_for_render(body) =~ ~s(<mj-all font-family=)
      end

      own =
        ~s(<mjml><mj-head><mj-attributes><mj-all font-family="Georgia" /></mj-attributes></mj-head><mj-body></mj-body></mjml>)

      refute VisualEditor.prepare_for_render(own) =~ "Helvetica"
    end
  end

  describe "rendering" do
    defp campaign(data, mjml_body) do
      %Mailings.Campaign{
        id: "mc_1",
        project_id: "p_1",
        subject: "Club news",
        mjml_body: mjml_body,
        data: data,
        settings: %Mailings.Campaign.Settings{type: :mjml}
      }
    end

    @plain "<mjml><mj-body><mj-section><mj-column><mj-text>Hi</mj-text></mj-column></mj-section></mj-body></mjml>"

    test "a visual campaign has an unsubscribe link and no font download" do
      output =
        %{"editor" => "visual"}
        |> campaign(@plain)
        |> Mailings.CampaignRenderer.render_preview()

      assert output.valid?
      assert output.html_body =~ "#unsubscribe-preview-link"
      refute output.html_body =~ "fonts.googleapis.com"
    end

    test "an MJML campaign written by hand is rendered as it is" do
      output = %{} |> campaign(@plain) |> Mailings.CampaignRenderer.render_preview()

      refute output.html_body =~ "unsubscribe-preview-link"
    end
  end

  describe "campaign editor" do
    setup do
      {root, user} = with_seed()
      %{root: root, user: user}
    end

    test "a new visual campaign opens in the visual editor", %{conn: conn, user: user} do
      {conn, project} = with_login_and_project(conn, user: user)

      conn =
        post(conn, Routes.campaign_path(conn, :post_new, project.id),
          campaign: %{"subject" => "Club news", "settings" => %{"type" => "visual"}}
        )

      assert redirected_to(conn, 302) =~ Routes.campaign_path(conn, :edit, project.id, "nmc_")
      [campaign] = Mailings.get_project_campaigns(project.id)
      assert campaign.settings.type == :mjml
      assert campaign.data["editor"] == "visual"

      html =
        conn
        |> recycle()
        |> get(Routes.campaign_path(conn, :edit, project.id, campaign.id))
        |> html_response(200)

      assert html =~ ~s(phx-hook="VisualMjmlEditor")
      assert html =~ "/js/visual-editor.js"
      assert html =~ "/js/fill-in.js"
      assert html =~ ~s(data-editor-view="fill")
      # Every user can switch to the code view
      assert html =~ ~s(data-editor-view="code")
      assert html =~ ~s(phx-hook="MjmlEditor")
      # The subject takes inserted text
      assert html =~ ~r/<input[^>]*data-insert-target[^>]*name="campaign\[subject\]"/
    end

    test "MJML written by hand opens in the code editor", %{conn: conn, user: user} do
      {conn, project} = with_login_and_project(conn, user: user)

      campaign =
        insert!(:mailings_campaign,
          project_id: project.id,
          settings: %{type: :mjml},
          mjml_body: "<mjml><mj-body></mj-body></mjml>"
        )

      html =
        conn
        |> get(Routes.campaign_path(conn, :edit, project.id, campaign.id))
        |> html_response(200)

      refute html =~ ~s(phx-hook="VisualMjmlEditor")
      assert html =~ ~s(phx-hook="MjmlEditor")
    end

    test "the choice is offered for new campaigns", %{conn: conn, user: user} do
      {conn, project} = with_login_and_project(conn, user: user)
      html = conn |> get(Routes.campaign_path(conn, :new, project.id)) |> html_response(200)
      assert html =~ ~s(value="visual")
    end
  end
end
