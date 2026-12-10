defmodule KeilaWeb.CampaignAttachmentsLiveTest do
  use KeilaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  alias Keila.Mailings.CampaignAttachments
  @endpoint KeilaWeb.Endpoint

  @pdf "%PDF-1.4\n1 0 obj << >> endobj\ntrailer << >>\n%%EOF\n"

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    campaign = insert!(:mailings_campaign, project_id: project.id)
    %{conn: conn, project: project, campaign: campaign}
  end

  test "uploading, downloading and removing a PDF in the editor", %{
    conn: conn,
    project: project,
    campaign: campaign
  } do
    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, html} = live(conn)
    assert html =~ "Attachments"
    assert html =~ "about a third larger"

    file =
      file_input(lv, "#campaign-attachment-form", :attachment, [
        %{name: "invitation.pdf", content: @pdf, type: "application/pdf"}
      ])

    render_upload(file, "invitation.pdf")
    html = render(lv)
    assert html =~ "invitation.pdf"
    assert [attachment] = CampaignAttachments.list(campaign)

    download =
      get(
        recycle(conn),
        Routes.campaign_attachment_path(conn, :show, project.id, campaign.id, attachment.id)
      )

    assert response(download, 200) == @pdf
    assert ["nosniff"] = get_resp_header(download, "x-content-type-options")

    lv |> element("button[phx-value-id='#{attachment.id}']") |> render_click()
    assert [] == CampaignAttachments.list(campaign)
    refute render(lv) =~ "invitation.pdf"
  end

  test "files that are no PDF are rejected", %{conn: conn, project: project, campaign: campaign} do
    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, _html} = live(conn)

    file =
      file_input(lv, "#campaign-attachment-form", :attachment, [
        %{name: "fake.pdf", content: "GIF89a", type: "application/pdf"}
      ])

    render_upload(file, "fake.pdf")
    assert render(lv) =~ "Only PDF files can be attached."
    assert [] == CampaignAttachments.list(campaign)
  end

  test "files of another project's campaign cannot be downloaded", %{
    conn: conn,
    project: project
  } do
    {:ok, other_project} =
      Keila.Projects.create_project(insert!(:user).id, params(:project))

    other = insert!(:mailings_campaign, project_id: other_project.id)

    path = Path.join(System.tmp_dir!(), "other-#{System.unique_integer([:positive])}")
    File.write!(path, @pdf)
    on_exit(fn -> File.rm(path) end)
    {:ok, attachment} = CampaignAttachments.add(other, %{path: path, filename: "x.pdf"})

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.campaign_attachment_path(conn, :show, project.id, other.id, attachment.id))
    end
  end

  test "the archive download option is saved with the campaign settings", %{
    conn: conn,
    project: project,
    campaign: campaign
  } do
    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, html} = live(conn)
    assert html =~ "Make attachments downloadable in the archive"
    assert html =~ "anyone who has the public link can also download them"

    lv
    |> form("#campaign-settings", %{
      "campaign" => %{"settings" => %{"archive_attachments" => "true"}}
    })
    |> render_submit()

    lv |> form("#campaign") |> render_submit()
    campaign = Keila.Mailings.get_campaign(campaign.id)
    assert campaign.settings.archive_attachments
    assert campaign.settings.type == :text
  end
end
