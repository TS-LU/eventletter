defmodule KeilaWeb.CampaignStatsControllerTest do
  use KeilaWeb.ConnCase

  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {root, user} = with_seed()
    %{conn: conn, root: root, user: user}
  end

  defp sent_campaign!(project, sent_at, subject) do
    campaign =
      insert!(:mailings_campaign, project_id: project.id, sent_at: sent_at, subject: subject)

    insert!(:message,
      campaign_id: campaign.id,
      project_id: project.id,
      sent_at: sent_at,
      clicked_at: sent_at
    )

    insert!(:message, campaign_id: campaign.id, project_id: project.id, sent_at: sent_at)
    campaign
  end

  test "project overview adds up campaigns of the chosen period", %{conn: conn, user: user} do
    {conn, project} = with_login_and_project(conn, user: user)
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    sent_campaign!(project, DateTime.add(now, -2, :day), "Recent issue")
    sent_campaign!(project, DateTime.add(now, -90, :day), "Older issue")

    html =
      conn
      |> get(Routes.campaign_stats_path(conn, :project, project.id, period: "30d"))
      |> html_response(200)

    assert html =~ "Recent issue"
    refute html =~ "Older issue"
    assert html =~ "50.0 %"

    html =
      conn |> get(Routes.campaign_stats_path(conn, :project, project.id)) |> html_response(200)

    assert html =~ "Older issue"

    html = conn |> get(Routes.project_path(conn, :show, project.id)) |> html_response(200)
    assert html =~ Routes.campaign_stats_path(conn, :project, project.id)
  end

  test "another project's overview is not reachable", %{conn: conn, user: user} do
    {conn, _project} = with_login_and_project(conn, user: user)
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.campaign_stats_path(conn, :project, other.id))
    end
  end

  test "instance overview shows numbers per project to admins only", %{
    conn: conn,
    root: root,
    user: user
  } do
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project, name: "Choir"))
    sent_campaign!(project, DateTime.utc_now() |> DateTime.truncate(:second), "Spring concert")

    {admin_conn, _} = with_login_and_project(conn, user: root)

    html =
      admin_conn |> get(Routes.campaign_stats_path(admin_conn, :instance)) |> html_response(200)

    assert html =~ ~s|id="instance-campaign-stats"|
    assert html =~ "Choir"
    refute html =~ "Spring concert"
    refute html =~ "@example"

    {user_conn, _} = with_login_and_project(build_conn(), user: user)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(user_conn, Routes.campaign_stats_path(user_conn, :instance))
    end
  end
end
