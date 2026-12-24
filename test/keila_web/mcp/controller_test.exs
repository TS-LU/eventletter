defmodule KeilaWeb.Mcp.ControllerTest do
  use KeilaWeb.ApiCase, async: false

  alias Keila.{Events, Polls}
  alias Keila.InstanceKeys.RateWindow

  @modern "2026-07-28"
  @legacy "2025-11-25"

  setup do
    set(enabled: true, rate_limit_per_minute: 60)
    RateWindow.reset()
    on_exit(&RateWindow.reset/0)
  end

  defp set(config) do
    old = Application.get_env(:keila, Keila.Mcp)
    Application.put_env(:keila, Keila.Mcp, config)

    on_exit(fn ->
      if old,
        do: Application.put_env(:keila, Keila.Mcp, old),
        else: Application.delete_env(:keila, Keila.Mcp)
    end)
  end

  defp modern(conn, method, params \\ %{}, headers \\ []) do
    params =
      Map.put(params, "_meta", %{
        "io.modelcontextprotocol/protocolVersion" => @modern,
        "io.modelcontextprotocol/clientCapabilities" => %{}
      })

    [
      {"mcp-protocol-version", @modern},
      {"mcp-method", method},
      {"mcp-name", params["name"]} | headers
    ]
    |> Enum.reject(&is_nil(elem(&1, 1)))
    |> Enum.reduce(conn, fn {name, value}, conn -> put_req_header(conn, name, value) end)
    |> rpc(method, params)
  end

  defp legacy(conn, method, params \\ %{}) do
    conn |> put_req_header("mcp-protocol-version", @legacy) |> rpc(method, params)
  end

  defp rpc(conn, method, params) do
    conn
    |> put_req_header("accept", "application/json, text/event-stream")
    |> post_json("/mcp", %{"jsonrpc" => "2.0", "id" => 1, "method" => method, "params" => params})
  end

  defp call(conn, name, arguments \\ %{}) do
    conn = modern(conn, "tools/call", %{"name" => name, "arguments" => arguments})
    json_response(conn, 200)["result"]
  end

  defp event!(project, attrs \\ %{}) do
    {:ok, event} =
      Events.create_event(
        project.id,
        Map.merge(%{"title" => "Summer party", "starts_at" => ~U[2099-06-01 18:00:00Z]}, attrs)
      )

    event
  end

  describe "access" do
    test "is off without MCP_ENABLED", %{authorized_conn: conn} do
      set(enabled: false)
      assert json_response(modern(conn, "tools/list"), 404)
    end

    test "is always off in the demo", %{authorized_conn: conn} do
      System.put_env("DEMO_MODE", "true")
      on_exit(fn -> System.delete_env("DEMO_MODE") end)
      assert json_response(modern(conn, "tools/list"), 404)
    end

    test "needs a valid key", %{conn: conn} do
      refused = modern(conn, "tools/list")
      assert json_response(refused, 401)
      assert ["Bearer resource_metadata=" <> _] = get_resp_header(refused, "www-authenticate")
      assert json_response(modern(put_token_header(conn, "wrong"), "tools/list"), 401)
    end

    test "a deleted key stops at once", context do
      {:ok, token} = Auth.create_api_key(context.user.id, context.project.id, "key")
      conn = put_token_header(context.conn, token.key)
      assert json_response(modern(conn, "tools/list"), 200)

      Auth.delete_project_api_key(context.project.id, token.id)
      assert json_response(modern(conn, "tools/list"), 401)
    end

    test "a member who is not responsible any more has no access", context do
      other = insert!(:activated_user)
      :ok = Keila.Roles.add_member(context.project, other.email, :responsible)
      :ok = Keila.Roles.set_role(context.project, context.user.id, :reader)
      assert json_response(modern(context.authorized_conn, "tools/list"), 401)
    end

    test "wrong keys are slowed down, a valid key still works", context do
      wrong = put_token_header(context.conn, "wrong")
      for _ <- 1..20, do: assert(json_response(modern(wrong, "tools/list"), 401))

      blocked = modern(wrong, "tools/list")
      assert json_response(blocked, 429)
      assert [_] = get_resp_header(blocked, "retry-after")

      assert json_response(modern(context.authorized_conn, "tools/list"), 200)
    end

    test "large messages are refused", %{authorized_conn: conn} do
      assert_raise Plug.Parsers.RequestTooLargeError, fn ->
        modern(conn, "tools/list", %{"text" => String.duplicate("a", 70_000)})
      end
    end

    test "requests without a key are not counted as wrong keys", context do
      for _ <- 1..25, do: modern(context.conn, "tools/list")
      assert json_response(modern(context.authorized_conn, "tools/list"), 200)
    end

    test "has a limit per key", %{authorized_conn: conn} do
      set(enabled: true, rate_limit_per_minute: 2)
      assert json_response(modern(conn, "tools/list"), 200)
      assert json_response(modern(conn, "tools/list"), 200)
      assert json_response(modern(conn, "tools/list"), 429)
    end

    test "refuses pages of other websites", %{authorized_conn: conn} do
      foreign = put_req_header(conn, "origin", "https://other.example")
      assert json_response(modern(foreign, "tools/list"), 403)

      own = put_req_header(conn, "origin", KeilaWeb.Endpoint.url())
      assert json_response(modern(own, "tools/list"), 200)
    end

    test "offers no stream and no session", %{authorized_conn: conn} do
      assert response(get(conn, "/mcp"), 405)
      assert response(delete(conn, "/mcp"), 405)
    end
  end

  describe "protocol 2026-07-28" do
    test "server/discover names versions and server", %{authorized_conn: conn} do
      result = json_response(modern(conn, "server/discover"), 200)["result"]
      assert @modern in result["supportedVersions"]
      assert result["resultType"] == "complete"
      assert result["cacheScope"] == "private"
      assert is_integer(result["ttlMs"])

      assert result["_meta"]["io.modelcontextprotocol/serverInfo"]["name"] == "EventLetter"
    end

    test "headers have to match the message", %{authorized_conn: conn} do
      wrong_method = modern(conn, "tools/list", %{}, [{"mcp-method", "tools/call"}])
      assert json_response(wrong_method, 400)["error"]["code"] == -32_020

      wrong_name = modern(conn, "tools/call", %{"name" => "list_events"}, [{"mcp-name", "x"}])
      assert json_response(wrong_name, 400)["error"]["code"] == -32_020

      wrong_version = modern(conn, "tools/list", %{}, [{"mcp-protocol-version", @legacy}])
      assert json_response(wrong_version, 400)["error"]["code"] == -32_020
    end

    test "an encoded tool name is decoded", %{authorized_conn: conn} do
      encoded = "=?base64?" <> Base.encode64("list_events") <> "?="
      conn = modern(conn, "tools/call", %{"name" => "list_events"}, [{"mcp-name", encoded}])
      assert json_response(conn, 200)["result"]["isError"] == false
    end

    test "an unknown version is refused with the known ones", %{authorized_conn: conn} do
      conn =
        conn
        |> put_req_header("mcp-protocol-version", "1900-01-01")
        |> rpc("tools/list", %{
          "_meta" => %{"io.modelcontextprotocol/protocolVersion" => "1900-01-01"}
        })

      error = json_response(conn, 400)["error"]
      assert error["code"] == -32_022

      assert error["data"] == %{
               "supported" => [@modern, @legacy, "2025-06-18", "2025-03-26"],
               "requested" => "1900-01-01"
             }
    end

    test "an unknown method answers 404", %{authorized_conn: conn} do
      assert json_response(modern(conn, "resources/list"), 404)["error"]["code"] == -32_601
    end
  end

  describe "protocol with initialize" do
    test "a client connects and lists the tools", %{authorized_conn: conn} do
      start = rpc(conn, "initialize", %{"protocolVersion" => "2025-06-18"})
      result = json_response(start, 200)["result"]
      assert result["protocolVersion"] == "2025-06-18"
      assert result["serverInfo"]["name"] == "EventLetter"
      assert get_resp_header(start, "mcp-session-id") == []

      ready =
        post_json(conn, "/mcp", %{"jsonrpc" => "2.0", "method" => "notifications/initialized"})

      assert response(ready, 202) == ""

      assert %{"tools" => [_ | _]} = json_response(legacy(conn, "tools/list"), 200)["result"]
      assert json_response(legacy(conn, "ping"), 200)["result"] == %{}
    end

    test "an unknown version is answered with the newest of these", %{authorized_conn: conn} do
      conn = rpc(conn, "initialize", %{"protocolVersion" => "1900-01-01"})
      assert json_response(conn, 200)["result"]["protocolVersion"] == @legacy
    end
  end

  test "malformed messages are refused", %{authorized_conn: conn} do
    for body <- [
          [],
          [%{"jsonrpc" => "2.0", "id" => 1, "method" => "ping"}],
          %{"id" => 1, "method" => "ping"},
          %{"jsonrpc" => "2.0", "id" => %{}, "method" => "ping"},
          %{"jsonrpc" => "2.0", "id" => 1, "method" => "ping", "params" => []}
        ] do
      assert json_response(post_json(conn, "/mcp", body), 400)["error"]
    end
  end

  describe "tools" do
    test "are exactly these, and only read", %{authorized_conn: conn} do
      tools = json_response(modern(conn, "tools/list"), 200)["result"]["tools"]

      assert Enum.map(tools, & &1["name"]) ==
               ~w(get_campaign get_event list_campaigns list_events list_groups list_polls)

      assert Enum.all?(tools, & &1["annotations"]["readOnlyHint"])
    end

    test "list events with numbers and pages", %{authorized_conn: conn, project: project} do
      event!(project)
      event!(project, %{"title" => "Autumn walk", "starts_at" => ~U[2099-10-01 08:00:00Z]})

      result = call(conn, "list_events", %{"limit" => 1})["structuredContent"]
      assert result["total"] == 2
      assert [%{"title" => "Summer party", "replies" => %{"total" => 0}}] = result["events"]

      result = call(conn, "list_events", %{"limit" => 1, "offset" => 1})["structuredContent"]
      assert [%{"title" => "Autumn walk"}] = result["events"]
    end

    test "never show people, codes, links and signatures", context do
      event =
        event!(context.project, %{
          "access_code" => "SECRET-CODE",
          "online_meeting_url" => "https://meet.example.org/SECRET-ROOM",
          "signatur" => "SECRET-SIGNATURE",
          "description" => "Bring a chair"
        })

      contact =
        insert!(:contact,
          project_id: context.project.id,
          email: "secret-person@example.org",
          first_name: "Secretia"
        )

      {:ok, _} = Events.add_participants(event, [contact.id], context.user.id)

      insert!(:contacts_segment,
        project_id: context.project.id,
        name: "Members",
        filter: %{"email" => "secret-person@example.org"}
      )

      campaign =
        insert!(:mailings_campaign, project_id: context.project.id, text_body: "SECRET-BODY")

      conn = context.authorized_conn

      results = [
        call(conn, "get_event", %{"id" => event.id}),
        call(conn, "list_events"),
        call(conn, "list_groups"),
        call(conn, "list_campaigns"),
        call(conn, "get_campaign", %{"id" => campaign.id}),
        call(conn, "list_polls")
      ]

      refute Enum.any?(results, & &1["isError"])
      refute Jason.encode!(results) =~ ~r/secret/i

      assert hd(results)["structuredContent"]["event"]["description"] == "Bring a chair"
      assert hd(results)["structuredContent"]["event"]["replies"]["total"] == 1

      assert [%{"name" => "Members", "active_contacts" => 1}] =
               Enum.at(results, 2)["structuredContent"]["groups"]
    end

    test "replace links and email addresses inside texts", context do
      event =
        event!(context.project, %{
          "title" => "Meeting https://meet.example.org/secret-a",
          "location" => "Online: meet.example.org?room=secret-b",
          "description" =>
            "Hall 3/4, 18.30. www.example.org/secret-c, zoommtg://x/secret-d or mailto:secret-e@example.org?subject=secret-h"
        })

      campaign =
        insert!(:mailings_campaign,
          project_id: context.project.id,
          subject: "News https://example.org/secret-f",
          preview_text: "See <https://example.org/secret-g>"
        )

      conn = context.authorized_conn
      shown = call(conn, "get_event", %{"id" => event.id})["structuredContent"]["event"]
      assert shown["title"] == "Meeting [link]"
      assert shown["location"] == "Online: [link]"
      assert shown["description"] =~ "Hall 3/4, 18.30. [link]"
      assert shown["description"] =~ "[email]"

      refute Jason.encode!(shown) =~ "secret"
      refute Jason.encode!(call(conn, "get_campaign", %{"id" => campaign.id})) =~ "secret"
    end

    test "list campaigns by status", %{authorized_conn: conn, project: project} do
      insert!(:mailings_campaign, project_id: project.id, subject: "Draft")

      insert!(:mailings_campaign,
        project_id: project.id,
        subject: "Sent",
        sent_at: ~U[2026-01-01 10:00:00Z]
      )

      result = call(conn, "list_campaigns", %{"status" => "sent"})["structuredContent"]
      assert [%{"subject" => "Sent", "status" => "sent"}] = result["campaigns"]
      assert result["total"] == 1
    end

    test "leave out opens and clicks for a few recipients", context do
      for {count, visible?} <- [{4, false}, {5, true}] do
        campaign =
          insert!(:mailings_campaign,
            project_id: context.project.id,
            sent_at: ~U[2026-01-01 10:00:00Z]
          )

        for _ <- 1..count do
          insert!(:message,
            project_id: context.project.id,
            campaign_id: campaign.id,
            opened_at: ~U[2026-01-01 11:00:00Z]
          )
        end

        numbers =
          call(context.authorized_conn, "get_campaign", %{"id" => campaign.id})[
            "structuredContent"
          ]["campaign"]["numbers"]

        assert numbers["recipients"] == count
        assert Map.has_key?(numbers, "opened") == visible?
        # Nothing was measured, so there is no zero either
        refute Map.has_key?(numbers, "clicked")
        refute Map.has_key?(numbers, "link_clicks")
      end
    end

    test "count clicks on links that are the same for everybody", context do
      campaign =
        insert!(:mailings_campaign,
          project_id: context.project.id,
          sent_at: ~U[2026-01-01 10:00:00Z]
        )

      for _ <- 1..5,
          do: insert!(:message, project_id: context.project.id, campaign_id: campaign.id)

      link =
        Keila.Repo.insert!(%Keila.Tracking.Link{
          campaign_id: campaign.id,
          url: "https://example.org"
        })

      Keila.Repo.insert!(%Keila.Tracking.LinkCount{
        link_id: link.id,
        campaign_id: campaign.id,
        day: ~D[2026-01-01],
        count: 3
      })

      result = call(context.authorized_conn, "get_campaign", %{"id" => campaign.id})
      assert result["structuredContent"]["campaign"]["numbers"]["link_clicks"] == 3
    end

    test "list polls with numbers", %{authorized_conn: conn, project: project} do
      {:ok, _} =
        Polls.create_poll(project.id, %{
          "title" => "Next meeting",
          "options" => [%{"starts_at" => ~U[2099-01-01 18:00:00Z]}]
        })

      result = call(conn, "list_polls")["structuredContent"]
      assert [%{"title" => "Next meeting", "answered" => 0}] = result["polls"]
    end

    test "do not reach another project", %{authorized_conn: conn, user: user} do
      {:ok, other} = Keila.Projects.create_project(user.id, params(:project))
      event = event!(other)
      campaign = insert!(:mailings_campaign, project_id: other.id)

      assert call(conn, "get_event", %{"id" => event.id})["isError"]
      assert call(conn, "get_campaign", %{"id" => campaign.id})["isError"]
      assert call(conn, "list_events")["structuredContent"]["total"] == 0
    end

    test "answer mistakes in the arguments", %{authorized_conn: conn} do
      for {name, arguments} <- [
            {"get_event", %{}},
            {"get_event", %{"id" => "nonsense"}},
            {"get_event", %{"id" => 5}},
            {"get_campaign", %{"id" => "nonsense"}},
            {"list_events", %{"limit" => 51}},
            {"list_events", %{"limit" => "1"}},
            {"list_events", %{"offset" => -1}},
            {"list_campaigns", %{"offset" => 9_223_372_036_854_775_808}},
            {"list_events", %{"period" => "never"}},
            {"list_events", %{"project_id" => "np_1"}},
            {"list_events", [1]}
          ] do
        assert call(conn, name, arguments)["isError"], inspect({name, arguments})
      end
    end

    test "an unknown tool is an error", %{authorized_conn: conn} do
      conn = modern(conn, "tools/call", %{"name" => "send_campaign"})
      assert json_response(conn, 200)["error"]["code"] == -32_602
    end
  end
end
