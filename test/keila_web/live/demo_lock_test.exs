defmodule KeilaWeb.DemoLockLiveTest do
  use KeilaWeb.ConnCase, async: false
  import Phoenix.LiveViewTest
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    campaign = insert!(:mailings_campaign, project_id: project.id)
    on_exit(fn -> System.delete_env("DEMO_MODE") end)
    %{conn: conn, project: project, campaign: campaign}
  end

  for event <- ["send", "schedule", "send-preview"] do
    test "the event #{event} is stopped in the demo", %{
      conn: conn,
      project: project,
      campaign: campaign
    } do
      System.put_env("DEMO_MODE", "true")
      path = Routes.campaign_path(conn, :edit, project.id, campaign.id)
      {:ok, lv, _html} = live(get(conn, path))

      render_hook(lv, unquote(event), %{"emails" => "a@example.org"})
      {redirected, flash} = assert_redirect(lv)
      assert redirected == path
      assert flash["error"] =~ "No emails are sent in the demo."

      campaign = Keila.Mailings.get_campaign(campaign.id)
      assert campaign.sent_at == nil
      assert campaign.scheduled_for == nil
    end
  end
end
