defmodule KeilaWeb.TableExportControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  alias Keila.CampaignGroups
  alias Keila.ProjectSettings

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        subject: "=Invitation",
        sent_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    %{conn: conn, project: project, campaign: campaign}
  end

  test "a member downloads the numbers of an email", %{
    conn: conn,
    project: project,
    campaign: campaign
  } do
    path = Routes.table_export_path(conn, :campaign, project.id, campaign.id)
    csv = conn |> get(path, %{"format" => "csv"}) |> response(200)
    assert csv =~ "'=Invitation"

    xlsx = get(conn, path, %{"format" => "xlsx"})
    assert <<"PK", _::binary>> = response(xlsx, 200)
    assert [disposition] = get_resp_header(xlsx, "content-disposition")
    today = Date.to_iso8601(Date.utc_today())
    assert disposition == ~s(attachment; filename="email_#{campaign.id}_#{today}.xlsx")
    assert get_resp_header(xlsx, "cache-control") == ["no-store"]
  end

  test "dossier and statistics", %{conn: conn, project: project, campaign: campaign} do
    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Fest"})
    {:ok, 1} = CampaignGroups.set_campaigns(group, [campaign.id])

    path = Routes.table_export_path(conn, :dossier, project.id, group.id)
    assert conn |> get(path) |> response(200) =~ "'=Invitation"

    path = Routes.table_export_path(conn, :statistics, project.id)
    assert conn |> get(path) |> response(200) =~ "'=Invitation"
  end

  test "items of other projects are not found", %{conn: conn, project: project} do
    {_conn, other} = with_login_and_project(build_conn(), user: insert!(:user))
    campaign = insert!(:mailings_campaign, project_id: other.id)
    path = Routes.table_export_path(conn, :campaign, project.id, campaign.id)

    assert_error_sent 404, fn -> get(conn, path) end
  end

  test "a project with exports off has none", %{
    conn: conn,
    project: project,
    campaign: campaign
  } do
    {:ok, _} = ProjectSettings.update(project.id, %{"export_level" => "off"})
    path = Routes.table_export_path(conn, :campaign, project.id, campaign.id)

    assert_error_sent 404, fn -> get(conn, path) end
  end

  test "an instance with exports off has none", %{
    conn: conn,
    project: project,
    campaign: campaign
  } do
    Keila.ExportHelpers.instance_exports("off")
    path = Routes.table_export_path(conn, :campaign, project.id, campaign.id)

    assert_error_sent 404, fn -> get(conn, path) end

    body =
      conn |> get(Routes.campaign_stats_path(conn, :project, project.id)) |> html_response(200)

    refute body =~ ~s(data-test="numbers-download")
  end

  test "the buttons follow the level of the project", %{conn: conn, project: project} do
    path = Routes.campaign_stats_path(conn, :project, project.id)
    assert conn |> get(path) |> html_response(200) =~ ~s(data-test="numbers-download")

    {:ok, _} = ProjectSettings.update(project.id, %{"export_level" => "off"})
    refute conn |> get(path) |> html_response(200) =~ ~s(data-test="numbers-download")
  end
end
