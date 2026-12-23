defmodule KeilaWeb.PublicCampaignAttachmentsTest do
  use KeilaWeb.ConnCase, async: true

  alias Keila.Mailings.CampaignAttachments

  @pdf "%PDF-1.4\n1 0 obj << >> endobj\ntrailer << >>\n%%EOF\n"

  setup do
    project = insert!(:project, group: insert!(:group))
    %{project: project}
  end

  defp sent_campaign!(project, type, archive? \\ false, public? \\ true) do
    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        subject: "Spring newsletter",
        text_body: "Hello **members**",
        public_link_enabled: public?,
        settings: %{type: type, archive_attachments: archive?}
      )

    path = Path.join(System.tmp_dir!(), "archive-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, @pdf)
    {:ok, file} = CampaignAttachments.add(campaign, %{path: path, filename: "Agenda <2027>.pdf"})
    File.rm!(path)

    campaign =
      campaign
      |> Ecto.Changeset.change(sent_at: DateTime.utc_now(:second))
      |> Keila.Repo.update!()

    {campaign, file}
  end

  defp file_path(conn, campaign, file, token \\ nil) do
    Routes.archive_file_path(
      conn,
      :show,
      campaign.public_key,
      file.id,
      token || CampaignAttachments.archive_token(file.id)
    )
  end

  test "the archive lists files without links by default", %{conn: conn, project: project} do
    {campaign, file} = sent_campaign!(project, :markdown)

    body =
      html_response(get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key)), 200)

    assert body =~ "Files sent with this email"
    assert body =~ "Agenda &lt;2027&gt;.pdf"
    assert body =~ "(1 KB)"
    assert body =~ "only available to the recipients"
    refute body =~ "/attachments/"

    assert_error_sent 404, fn -> get(conn, file_path(conn, campaign, file)) end
  end

  test "with the option, files can be downloaded with a valid token", %{
    conn: conn,
    project: project
  } do
    {campaign, file} = sent_campaign!(project, :markdown, true)

    conn1 = get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key))
    body = html_response(conn1, 200)
    assert body =~ file_path(conn, campaign, file)
    assert [csp] = get_resp_header(conn1, "content-security-policy")
    assert csp =~ "allow-downloads"

    download = get(conn, file_path(conn, campaign, file))
    assert response(download, 200) == @pdf
    assert ["application/pdf"] = get_resp_header(download, "content-type")
    assert ["nosniff"] = get_resp_header(download, "x-content-type-options")
    assert ["private, no-store"] = get_resp_header(download, "cache-control")
    assert [disposition] = get_resp_header(download, "content-disposition")
    assert disposition =~ ~s(attachment; filename="Agenda _2027_.pdf")

    assert_error_sent 404, fn -> get(conn, file_path(conn, campaign, file, "wrong")) end

    # Switching the option off stops the links
    campaign
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.put_embed(
      :settings,
      Ecto.Changeset.change(campaign.settings, archive_attachments: false)
    )
    |> Keila.Repo.update!()

    assert_error_sent 404, fn -> get(conn, file_path(conn, campaign, file)) end
  end

  test "no downloads when the campaign is not public", %{conn: conn, project: project} do
    {campaign, file} = sent_campaign!(project, :markdown, true, false)
    assert_error_sent 404, fn -> get(conn, file_path(conn, campaign, file)) end
  end

  test "a token is only valid for its own file", %{conn: conn, project: project} do
    {campaign, file} = sent_campaign!(project, :markdown, true)
    {_other_campaign, other_file} = sent_campaign!(project, :markdown, true)
    token = CampaignAttachments.archive_token(other_file.id)

    assert_error_sent 404, fn -> get(conn, file_path(conn, campaign, file, token)) end
    # The file of another campaign cannot be loaded through this campaign
    assert_error_sent 404, fn -> get(conn, file_path(conn, campaign, other_file)) end
  end

  test "text campaigns list the files below the text", %{conn: conn, project: project} do
    {campaign, file} = sent_campaign!(project, :text, true)

    body =
      text_response(get(conn, Routes.public_campaign_path(conn, :show, campaign.public_key)), 200)

    assert body =~ "Hello **members**"
    assert body =~ "- Agenda <2027>.pdf (1 KB)"
    assert body =~ file_path(conn, campaign, file)
  end
end
