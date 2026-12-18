defmodule KeilaWeb.Operations.MaintenanceTest do
  use KeilaWeb.ConnCase, async: false
  use Keila.Repo
  use Oban.Testing, repo: Keila.Repo

  alias Keila.InstanceKeys
  alias Keila.Mailings.DeliverScheduledCampaignsWorker
  alias Keila.Operations.{Maintenance, NoticeWorker, Sending}

  setup %{conn: conn} do
    {root, user} = with_seed()
    {admin_conn, project} = with_login_and_project(conn, user: root)
    {user_conn, _} = with_login_and_project(conn, user: user)

    %{conn: conn, admin_conn: admin_conn, user_conn: user_conn, root: root, project: project}
  end

  defp set(module, config) do
    old = Application.get_env(:keila, module)
    Application.put_env(:keila, module, config)

    on_exit(fn ->
      if old,
        do: Application.put_env(:keila, module, old),
        else: Application.delete_env(:keila, module)
    end)
  end

  test "switching twice changes nothing and nothing is sent meanwhile", %{root: root} do
    assert {:ok, %{enabled: true}} = Maintenance.enable("Back at ten", 120, "ab12")
    assert {:unchanged, %{message: "Back at ten"}} = Maintenance.enable(nil, 600, "cd34")
    assert Sending.held?()
    refute Sending.state().held

    assert_enqueued(
      worker: NoticeWorker,
      args: %{"user_id" => root.id, "kind" => "maintenance_on"}
    )

    assert {:ok, %{enabled: false}} = Maintenance.disable()
    assert {:unchanged, _} = Maintenance.disable()
    refute Sending.held?()
  end

  test "the queues rest, except the one of the system emails" do
    queues = [mailer: 5, system_mailer: 5]
    assert Maintenance.queues(queues) == queues

    Maintenance.enable(nil, 600, "ab12")

    assert Maintenance.queues(queues) == [mailer: [limit: 5, paused: true], system_mailer: 5]
  end

  test "newsletters that became due wait for a person", %{project: project} do
    Maintenance.enable(nil, 600, "ab12")
    sender = insert!(:mailings_sender, project_id: project.id)

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        scheduled_for: DateTime.utc_now(:second) |> DateTime.add(-60)
      )

    Maintenance.disable()
    DeliverScheduledCampaignsWorker.perform(%Oban.Job{})

    assert Repo.reload!(campaign).sent_at == nil
    assert Sending.missed_campaigns() |> Enum.map(& &1.id) == [campaign.id]
  end

  test "visitors and the project API get 503, health and administrators pass", %{
    conn: conn,
    admin_conn: admin_conn,
    user_conn: user_conn,
    project: project
  } do
    Maintenance.enable("Back at ten", 120, "ab12")

    for conn <- [conn, user_conn] do
      response = get(conn, "/")
      assert html_response(response, 503) =~ "Back at ten"
      assert Plug.Conn.get_resp_header(response, "retry-after") == ["120"]
    end

    german = Plug.Conn.put_req_header(conn, "accept-language", "de-DE,de;q=0.9")
    assert html_response(get(german, "/"), 503) =~ "Diese Seite wird gerade gewartet"
    assert html_response(get(conn, "/auth/register"), 503)
    assert html_response(get(conn, "/forms/unknown"), 503)
    assert json_response(get(conn, "/api/v1/campaigns"), 503)
    assert html_response(get(conn, "/auth/login"), 200)
    assert get(conn, "/health/live").status == 200

    body = html_response(get(admin_conn, "/"), 200)
    assert body =~ "data-maintenance"
    assert body =~ "/admin/maintenance"
  end

  test "unsubscribing works and is stored, also in one click", %{conn: conn, project: project} do
    contact = insert!(:contact, project_id: project.id)

    message =
      insert!(:message,
        project_id: project.id,
        contact_id: contact.id,
        campaign_id: nil,
        recipient_email: contact.email
      )

    link = Keila.Mailings.get_unsubscribe_link(project.id, message.id)
    path = URI.parse(link).path
    Maintenance.enable(nil, 600, "ab12")

    assert html_response(get(conn, path), 200)
    assert Repo.reload!(contact).status == :active

    assert post(conn, path, %{"List-Unsubscribe" => "One-Click"}).status == 200
    assert Repo.reload!(contact).status == :unsubscribed
  end

  test "links in emails lead on without being counted", %{conn: conn, project: project} do
    {:ok, _} = Keila.ProjectSettings.update(project.id, %{"tracking_level" => "counted"})
    campaign = insert!(:mailings_campaign, project_id: project.id)
    url = "https://example.org/page"
    link = Keila.Tracking.get_or_register_link(url, campaign.id)

    old_click =
      Keila.Tracking.get_tracking_path(KeilaWeb.Endpoint, :click, %{
        campaign_id: campaign.id,
        message_id: "nm_unknown",
        url: url
      })

    key = Application.get_env(:keila, KeilaWeb.Endpoint) |> Keyword.fetch!(:secret_key_base)

    hmac =
      :crypto.mac(:hmac, :sha256, key, "counted-link:" <> link.id)
      |> Base.url_encode64(padding: false)

    Maintenance.enable(nil, 600, "ab12")

    assert redirected_to(get(conn, old_click), 302) == url
    assert Repo.aggregate(Keila.Tracking.Click, :count) == 0
    counting = Routes.tracking_path(KeilaWeb.Endpoint, :count_click, link.id, hmac)
    assert redirected_to(get(conn, counting), 302) == url
    assert Repo.aggregate(Keila.Tracking.LinkCount, :count) == 0

    Maintenance.disable()
    get(conn, counting)
    assert Repo.aggregate(Keila.Tracking.LinkCount, :count) == 1
  end

  test "the reset of a password and the sign-in stay open", %{conn: conn} do
    Maintenance.enable(nil, 600, "ab12")

    for path <- ["/auth/login", "/auth/reset", "/auth/reset/unknown", "/auth/logout"] do
      refute get(conn, path).status == 503, path
    end
  end

  test "the jobs of every minute do not pile up" do
    for worker <- [
          DeliverScheduledCampaignsWorker,
          Keila.Mailings.CampaignRenderRescueWorker
        ] do
      {:ok, _} = Oban.insert(worker.new(%{}))
      {:ok, %{conflict?: true}} = Oban.insert(worker.new(%{}))
      assert length(all_enqueued(worker: worker)) == 1
    end
  end

  test "an administrator ends it on a page of its own", %{admin_conn: conn} do
    Maintenance.enable(nil, 600, "ab12")
    assert html_response(get(conn, "/admin/maintenance"), 200)
    assert Maintenance.enabled?()

    conn = post(conn, "/admin/maintenance")
    assert redirected_to(conn) == "/admin/maintenance"
    refute Maintenance.enabled?()
  end

  test "the instance interface switches it, with history", %{conn: conn} do
    set(InstanceKeys, enabled: true, rate_limit_per_minute: 60)
    InstanceKeys.RateWindow.reset()
    {:ok, token} = InstanceKeys.create(%{name: "Operations", rights: ["maintenance"]})

    api =
      conn
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> token.key)
      |> Plug.Conn.put_req_header("content-type", "application/json")

    put_state = fn body -> put(api, "/api/admin/v1/maintenance", Jason.encode!(body)) end

    for body <- [%{}, %{"enabled" => "yes"}, %{"enabled" => true, "retry_after_seconds" => 0}] do
      assert json_response(put_state.(body), 400)
    end

    data = json_response(put_state.(%{"enabled" => true, "message" => "Soon"}), 200)["data"]
    assert %{"enabled" => true, "message" => "Soon", "retry_after_seconds" => 600} = data

    data = json_response(put_state.(%{"enabled" => false}), 200)["data"]
    assert %{"enabled" => false} = data

    actions = InstanceKeys.events() |> Enum.map(& &1.action)
    assert "maintenance_on" in actions
    assert "maintenance_off" in actions
  end
end
