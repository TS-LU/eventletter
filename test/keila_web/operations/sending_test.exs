defmodule KeilaWeb.Operations.SendingTest do
  use KeilaWeb.ConnCase, async: false
  use Keila.Repo
  use Oban.Testing, repo: Keila.Repo
  import Swoosh.TestAssertions

  alias Keila.InstanceKeys
  alias Keila.Mailings.{DeliverScheduledCampaignsWorker, DeliveryWorker, Scheduler}
  alias Keila.Operations.{NoticeWorker, Sending}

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

  defp due_campaign(project) do
    sender = insert!(:mailings_sender, project_id: project.id)
    at = DateTime.utc_now(:second) |> DateTime.add(-60)

    insert!(:mailings_campaign,
      project_id: project.id,
      sender_id: sender.id,
      scheduled_for: at
    )
  end

  test "holding and releasing is idempotent and tells the administrators", %{root: root} do
    refute Sending.held?()
    assert {:ok, %{held: true, reason: "Example reason"}} = Sending.hold("Example reason", "ab12")
    assert {:unchanged, %{reason: "Example reason"}} = Sending.hold("Another", "cd34")

    assert_enqueued(worker: NoticeWorker, args: %{"user_id" => root.id, "kind" => "held"})
    assert length(all_enqueued(worker: NoticeWorker)) == 1

    assert :ok = perform_job(NoticeWorker, %{"user_id" => root.id, "kind" => "held"})
    assert_email_sent(subject: "Sending is held")

    assert {:ok, %{held: false, reason: nil}} = Sending.release()
    assert {:unchanged, _} = Sending.release()
    assert_enqueued(worker: NoticeWorker, args: %{"kind" => "released"})
  end

  test "a queued message stays in the queue while sending is held", %{project: project} do
    message =
      insert!(:message,
        project_id: project.id,
        campaign_id: nil,
        status: :queued,
        recipient_email: "guest@example.org"
      )

    Sending.hold(nil, "ab12")

    assert {:cancel, :sending_held} =
             perform_job(DeliveryWorker, %{"message_id" => message.id})

    assert %{status: :ready, queued_at: nil, sent_at: nil} = Repo.reload!(message)
    assert_no_email_sent()
  end

  test "nothing is queued while sending is held", %{project: project} do
    sender = insert!(:mailings_sender, project_id: project.id)

    message =
      insert!(:message,
        project_id: project.id,
        sender_id: sender.id,
        campaign_id: nil,
        status: :ready,
        recipient_email: "guest@example.org"
      )

    Sending.hold(nil, "ab12")
    {:ok, scheduler} = start_supervised({Scheduler, []})
    send(scheduler, :tick)
    _ = :sys.get_state(scheduler)

    refute_enqueued(worker: DeliveryWorker)
    assert Repo.reload!(message).status == :ready
  end

  describe "newsletters that were due during a hold" do
    setup %{project: project} do
      Sending.hold(nil, "ab12")
      campaign = due_campaign(project)
      DeliverScheduledCampaignsWorker.perform(%Oban.Job{})
      %{campaign: campaign}
    end

    test "the scheduler reads held and missed from the same row version" do
      test = self()
      handler = "sending-state-#{inspect(test)}"

      :ok =
        :telemetry.attach(
          handler,
          [:keila, :repo, :query],
          fn _, _, meta, _ ->
            if self() == test and String.contains?(meta.query, "operations_sending"),
              do: send(test, :sending_state_read)
          end,
          nil
        )

      try do
        DeliverScheduledCampaignsWorker.perform(%Oban.Job{})
        assert_received :sending_state_read
        refute_received :sending_state_read
      after
        :telemetry.detach(handler)
      end
    end

    test "wait for a person by default", %{campaign: campaign, admin_conn: conn, project: project} do
      assert Repo.reload!(campaign).sent_at == nil
      Sending.release()

      assert Sending.missed_campaigns() |> Enum.map(& &1.id) == [campaign.id]
      DeliverScheduledCampaignsWorker.perform(%Oban.Job{})
      assert %{sent_at: nil, scheduled_for: %DateTime{}} = Repo.reload!(campaign)

      list = html_response(get(conn, Routes.campaign_path(conn, :index, project.id)), 200)
      assert list =~ "Held, was due:"

      # A new time ends the waiting.
      later = %{Repo.reload!(campaign) | scheduled_for: DateTime.utc_now(:second)}
      refute Sending.missed?(later, Sending.state())
    end

    test "a missed campaign can be sent, rescheduled or unscheduled", %{
      campaign: campaign,
      project: project,
      admin_conn: conn
    } do
      insert!(:contact, project_id: project.id)
      second = due_campaign(project)
      assert {:ok, _} = Sending.release(:keep_paused)
      edit = Routes.campaign_path(conn, :edit, project.id, campaign.id)
      assert html_response(get(conn, edit), 200) =~ "showSendMenu = true"

      later = DateTime.add(DateTime.utc_now(:second), 1, :day)

      assert {:ok, %{scheduled_for: ^later}} =
               Keila.Mailings.schedule_campaign(campaign.id, %{scheduled_for: later})

      assert {:ok, %{scheduled_for: nil}} =
               Keila.Mailings.schedule_campaign(second.id, %{scheduled_for: nil})

      assert Repo.reload!(campaign).scheduled_for == later
      assert is_nil(Repo.reload!(second).scheduled_for)
      assert Sending.missed_campaigns() == []

      other = due_campaign(project)
      assert {:error, _} = Keila.Mailings.schedule_campaign(other.id, %{scheduled_for: nil})
    end

    test "can be skipped", %{campaign: campaign} do
      Sending.release(:skip_missed)
      assert %{sent_at: nil, scheduled_for: nil} = Repo.reload!(campaign)
      assert Sending.missed_campaigns() == []
    end

    test "can be sent", %{campaign: campaign} do
      Sending.release(:send_missed)
      assert Sending.missed_campaigns() == []

      assert Keila.Mailings.get_campaigns_to_be_delivered(DateTime.utc_now())
             |> Enum.any?(&(&1.id == campaign.id))
    end
  end

  test "every start holds with SENDING_START_HELD, also after a release" do
    Sending.hold(nil, "ab12")
    Sending.release()
    set(Sending, start_held: true)

    assert :ignore = Sending.hold_at_start()
    assert %{held: true, set_by: "start"} = Sending.state()
    assert %{state: "held", start_held: true} = Sending.view()
  end

  test "without SENDING_START_HELD the stored state stays" do
    Sending.hold("Example reason", "ab12")
    assert :ignore = Sending.hold_at_start()
    assert Sending.held?()
  end

  describe "instance interface" do
    setup %{conn: conn} do
      set(InstanceKeys, enabled: true, rate_limit_per_minute: 60)
      InstanceKeys.RateWindow.reset()
      {:ok, token} = InstanceKeys.create(%{name: "Operations", rights: ["sending"]})

      api =
        conn
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> token.key)
        |> Plug.Conn.put_req_header("content-type", "application/json")

      %{api: api, token: token}
    end

    defp put_sending(conn, body),
      do: put(conn, "/api/admin/v1/sending", Jason.encode!(body))

    test "holds and releases, with history", %{api: api, token: token} do
      body = %{"state" => "held", "reason" => "Example reason"}
      data = json_response(put_sending(api, body), 200)["data"]

      assert %{"state" => "held", "reason" => "Example reason", "start_held" => false} = data
      assert data["set_by"] == token.data["hint"]
      assert json_response(put_sending(api, body), 200)["data"] == data

      data = json_response(put_sending(api, %{"state" => "open"}), 200)["data"]
      assert %{"state" => "open", "reason" => nil} = data

      actions = InstanceKeys.events() |> Enum.map(& &1.action)
      assert Enum.count(actions, &(&1 == "sending_held")) == 1
      assert Enum.count(actions, &(&1 == "sending_released")) == 1
    end

    test "refuses what it does not know", %{api: api} do
      for body <- [
            %{},
            %{"state" => "paused"},
            %{"state" => "held", "reason" => String.duplicate("a", 201)},
            %{"state" => "open", "on_resume" => "later"}
          ] do
        assert json_response(put_sending(api, body), 400)
      end

      refute Sending.held?()
    end

    test "needs the right", %{conn: conn} do
      {:ok, token} = InstanceKeys.create(%{name: "Monitoring", rights: ["status"]})

      conn =
        conn
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> token.key)
        |> Plug.Conn.put_req_header("content-type", "application/json")

      assert json_response(put_sending(conn, %{"state" => "held"}), 403)
      refute Sending.held?()
    end

    test "takes small requests only", %{api: api} do
      body = %{"state" => "held", "reason" => String.duplicate("a", 5000)}

      assert_error_sent 413, fn -> put_sending(api, body) end
    end
  end

  test "the project API answers 503 to requests that would send", %{
    conn: conn,
    project: project,
    root: root
  } do
    {:ok, key} = Keila.Auth.create_api_key(root.id, project.id, "Example", ["send"])
    Sending.hold(nil, "ab12")
    campaign = due_campaign(project)

    conn =
      conn
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> key.key)
      |> Plug.Conn.put_req_header("content-type", "application/json")

    for path <- [
          Routes.api_campaign_path(conn, :deliver, campaign.id),
          Routes.api_campaign_path(conn, :schedule, campaign.id),
          "/api/v1/messages"
        ] do
      body = Jason.encode!(%{"data" => %{}})
      response = post(conn, path, body)

      assert %{"errors" => [%{"title" => "sending_held"}]} = json_response(response, 503)
    end
  end

  test "the band shows the reason, the key only to administrators", %{
    admin_conn: admin_conn,
    user_conn: user_conn
  } do
    refute html_response(get(user_conn, "/"), 200) =~ "data-sending-held"

    Sending.hold("Example reason", "ab12")

    body = html_response(get(user_conn, "/"), 200)
    assert body =~ "data-sending-held"
    assert body =~ "Example reason"
    refute body =~ "ab12"
    refute body =~ "/admin/sending"

    body = html_response(get(admin_conn, "/"), 200)
    assert body =~ "ab12"
    assert body =~ "/admin/sending"
  end

  test "an administrator releases on a page of its own", %{
    admin_conn: conn,
    user_conn: user_conn
  } do
    Sending.hold(nil, "ab12")
    assert_error_sent 404, fn -> get(user_conn, "/admin/sending") end

    body = html_response(get(conn, "/admin/sending"), 200)
    assert body =~ ~r/value="keep_paused" checked/
    assert Sending.held?()

    conn = post(conn, "/admin/sending", %{"on_resume" => "keep_paused"})
    assert redirected_to(conn) == "/admin/sending"
    refute Sending.held?()
  end
end
