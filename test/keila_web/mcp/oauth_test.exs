defmodule KeilaWeb.Mcp.OauthTest do
  use KeilaWeb.ConnCase, async: false

  import Ecto.Query
  alias Keila.{Auth, Mcp, Projects, Repo, Roles}
  alias Keila.Auth.Token
  alias Keila.InstanceKeys.RateWindow
  alias Keila.Mcp.{Connection, Connections}

  @client "https://assistant.example/oauth/client.json"
  @return_to "https://assistant.example/api/mcp/auth_callback"
  @verifier String.duplicate("abcdefghij", 5)
  @challenge :sha256 |> :crypto.hash(@verifier) |> Base.url_encode64(padding: false)

  setup do
    put_config(Mcp,
      enabled: true,
      rate_limit_per_minute: 60,
      client_hosts: ["assistant.example"]
    )

    document(%{
      "client_id" => @client,
      "client_name" => "Test Assistant",
      "redirect_uris" => [@return_to, "http://localhost/callback", "http://127.0.0.1/callback"]
    })

    RateWindow.reset()
    on_exit(&RateWindow.reset/0)
  end

  defp put_config(module, config) do
    old = Application.get_env(:keila, module)
    Application.put_env(:keila, module, config)

    on_exit(fn ->
      if old,
        do: Application.put_env(:keila, module, old),
        else: Application.delete_env(:keila, module)
    end)
  end

  defp document(document) do
    test = self()

    put_config(Mcp.Client,
      loader: fn id ->
        send(test, {:loaded, id})
        {:ok, document}
      end
    )
  end

  defp resource, do: KeilaWeb.Endpoint.url() <> "/mcp"

  defp request(changes \\ %{}) do
    %{
      "response_type" => "code",
      "client_id" => @client,
      "redirect_uri" => @return_to,
      "state" => "a b&c",
      "code_challenge" => @challenge,
      "code_challenge_method" => "S256",
      "resource" => resource(),
      "scope" => "read"
    }
    |> Map.merge(changes)
    |> Map.reject(fn {_, value} -> is_nil(value) end)
  end

  defp authorize(conn, changes \\ %{}), do: get(conn, "/oauth/authorize", request(changes))

  defp signed_request(conn) do
    conn
    |> html_response(200)
    |> Floki.parse_document!()
    |> Floki.attribute("[name=request]", "value")
    |> hd()
  end

  defp decide(conn, project_id, changes \\ %{}) do
    form = %{
      "request" => conn |> authorize() |> signed_request(),
      "project_id" => project_id,
      "decision" => "allow",
      "step_up" => %{"current_password" => @password}
    }

    post(conn, "/oauth/authorize", Map.merge(form, changes))
  end

  defp answer(conn) do
    uri = conn |> redirected_to(303) |> URI.parse()
    {URI.to_string(%{uri | query: nil}), URI.decode_query(uri.query)}
  end

  defp code(conn, project_id) do
    {@return_to, %{"code" => code}} = conn |> decide(project_id) |> answer()
    code
  end

  defp token(params) do
    build_conn()
    |> put_req_header("content-type", "application/x-www-form-urlencoded")
    |> post("/oauth/token", URI.encode_query(params))
  end

  defp exchange(code, changes \\ %{}) do
    %{
      "grant_type" => "authorization_code",
      "code" => code,
      "client_id" => @client,
      "redirect_uri" => @return_to,
      "code_verifier" => @verifier,
      "resource" => resource()
    }
    |> Map.merge(changes)
    |> token()
  end

  defp refresh(token, changes \\ %{}) do
    %{"grant_type" => "refresh_token", "refresh_token" => token, "client_id" => @client}
    |> Map.merge(changes)
    |> token()
  end

  defp mcp(token, method, params \\ %{}) do
    build_conn()
    |> put_req_header("authorization", "Bearer #{token}")
    |> put_req_header("content-type", "application/json")
    |> post(
      "/mcp",
      Jason.encode!(%{"jsonrpc" => "2.0", "id" => 1, "method" => method, "params" => params})
    )
  end

  defp tools(token) do
    for tool <- json_response(mcp(token, "tools/list"), 200)["result"]["tools"], do: tool["name"]
  end

  defp connect_client(conn, project),
    do: conn |> code(project.id) |> exchange() |> json_response(200)

  # A second member, so that the first one may get another role
  defp set_role(project, user, role) do
    other = insert!(:user)
    :ok = Roles.add_member(project, other.email, :responsible)
    :ok = Roles.set_role(project, user.id, role)
  end

  describe "metadata" do
    test "leads from a refused request to the endpoints", %{conn: conn} do
      refused = post(conn, "/mcp", %{})
      assert refused.status == 401
      [challenge] = get_resp_header(refused, "www-authenticate")
      [_, address] = Regex.run(~r/resource_metadata="([^"]+)"/, challenge)
      assert challenge =~ ~s(scope="read")
      refute challenge =~ "error="

      metadata = conn |> get(URI.parse(address).path) |> json_response(200)
      assert metadata["resource"] == resource()
      assert metadata["authorization_servers"] == [KeilaWeb.Endpoint.url()]

      server = conn |> get("/.well-known/oauth-authorization-server") |> json_response(200)
      assert server["issuer"] == KeilaWeb.Endpoint.url()
      assert server["code_challenge_methods_supported"] == ["S256"]
      assert server["client_id_metadata_document_supported"]
      assert server["authorization_response_iss_parameter_supported"]
      assert server["token_endpoint_auth_methods_supported"] == ["none"]
    end

    test "nothing exists while the interface is off", %{conn: conn} do
      conn = with_login(conn)
      put_config(Mcp, enabled: false)

      for path <- [
            "/.well-known/oauth-protected-resource",
            "/.well-known/oauth-protected-resource/mcp",
            "/.well-known/oauth-authorization-server",
            "/account/assistants"
          ],
          do: assert(get(conn, path).status == 404)

      assert authorize(conn).status == 404
      assert exchange("x").status == 404
      refute_received {:loaded, _}
    end
  end

  describe "the request of a client" do
    test "is shown with name, host and target, and not in a frame", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      conn = authorize(conn)
      html = html_response(conn, 200)

      assert html =~ "Test Assistant"
      assert html =~ project.name

      assert html
             |> Floki.parse_document!()
             |> Floki.find("[data-test=mcp-redirect-host]")
             |> Floki.text() =~ "assistant.example"

      refute html =~ "mcp-local-warning"
      assert get_resp_header(conn, "content-security-policy") == ["frame-ancestors 'none'"]
      assert get_resp_header(conn, "x-frame-options") == ["DENY"]
      assert get_resp_header(conn, "cache-control") == ["no-store"]
    end

    test "from a host that is not permitted is not even fetched", %{conn: conn} do
      conn = with_login(conn)

      for id <- [
            "https://evil.example/client.json",
            "https://assistant.example.evil.example/client.json",
            "https://assistant.example@evil.example.org/client.json",
            "http://assistant.example/client.json",
            "https://assistant.example:8443/client.json",
            "https://assistant.example/",
            "https://assistant.example/a/../client.json",
            "https://assistant.example/client.json#x",
            "client",
            nil
          ],
          do: assert(html_response(authorize(conn, %{"client_id" => id}), 400) =~ "not permitted")

      refute_received {:loaded, _}
    end

    test "can come from any host when the operator allows it", %{conn: conn} do
      put_config(Mcp, enabled: true, client_hosts: ["*"])
      id = "https://other.example/client.json"
      document(%{"client_id" => id, "client_name" => "X", "redirect_uris" => [@return_to]})
      assert conn |> with_login() |> authorize(%{"client_id" => id}) |> html_response(200)
    end

    test "is refused when the document belongs to another address", %{conn: conn} do
      document(%{
        "client_id" => "https://assistant.example/other",
        "client_name" => "X",
        "redirect_uris" => [@return_to]
      })

      assert conn |> with_login() |> authorize() |> html_response(400)
    end

    test "never leads to an address that is not in the document", %{conn: conn} do
      conn = with_login(conn)

      for uri <- [
            "https://evil.example/",
            @return_to <> "/x",
            @return_to <> "?x=1",
            "https://assistant.example:444/api/mcp/auth_callback",
            "http://localhost:3000/other",
            "http://localhost.evil.example/callback",
            "http://user@localhost/callback",
            "https://localhost/callback",
            "javascript:alert(1)",
            nil
          ],
          do: assert(html_response(authorize(conn, %{"redirect_uri" => uri}), 400) =~ "not valid")
    end

    test "of a program on the computer may use any port and shows a warning", %{conn: conn} do
      conn = with_login(conn)

      for uri <- ["http://localhost:3118/callback", "http://127.0.0.1:55555/callback"],
          do:
            assert(
              html_response(authorize(conn, %{"redirect_uri" => uri}), 200) =~ "mcp-local-warning"
            )
    end

    test "needs PKCE with S256 and this resource", %{conn: conn} do
      conn = with_login(conn)

      for {changes, error} <- [
            {%{"response_type" => "token"}, "unsupported_response_type"},
            {%{"code_challenge" => nil}, "invalid_request"},
            {%{"code_challenge" => "short"}, "invalid_request"},
            {%{"code_challenge_method" => "plain"}, "invalid_request"},
            {%{"code_challenge_method" => nil}, "invalid_request"},
            {%{"resource" => "https://other.example/mcp"}, "invalid_target"}
          ] do
        assert {@return_to, params} = conn |> authorize(changes) |> answer()

        assert params == %{
                 "error" => error,
                 "state" => "a b&c",
                 "iss" => KeilaWeb.Endpoint.url()
               }
      end
    end
  end

  describe "the sign-in" do
    test "leads back to the request once", %{conn: conn} do
      {_root, user} = with_seed()
      conn = authorize(conn)
      assert redirected_to(conn) == "/auth/login"

      conn =
        post(recycle(conn), "/auth/login", user: %{email: user.email, password: @password})

      conn = conn |> recycle() |> get(redirected_to(conn))
      assert "/oauth/authorize?" <> query = redirected_to(conn)
      assert URI.decode_query(query) == request()

      conn = conn |> recycle() |> get(redirected_to(conn))
      assert html_response(conn, 200) =~ "Test Assistant"
      assert conn |> recycle() |> get("/") |> html_response(200)
    end

    test "ignores a cookie that was not signed here", %{conn: conn} do
      conn = conn |> with_login() |> recycle() |> put_req_cookie("_el_connect", "x=1")
      assert conn |> get("/") |> html_response(200)
    end
  end

  describe "the decision" do
    test "returns a code with state and issuer", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      assert {@return_to, params} = conn |> decide(project.id) |> answer()
      assert %{"code" => _, "state" => "a b&c"} = params
      assert params["iss"] == KeilaWeb.Endpoint.url()
      # Not a connection before the code is exchanged
      assert Connections.list_for_project(project.id) == []
    end

    test "can be no, without a password", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      changes = %{"decision" => "deny", "step_up" => %{}}

      assert {@return_to, %{"error" => "access_denied", "state" => "a b&c"}} =
               conn |> decide(project.id, changes) |> answer()

      assert Repo.aggregate(Connection, :count) == 0
    end

    test "needs the password", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      changes = %{"step_up" => %{"current_password" => "wrong"}}
      assert html_response(decide(conn, project.id, changes), 400) =~ "password is not correct"
      assert Repo.aggregate(Connection, :count) == 0
    end

    test "is only possible for own projects", %{conn: conn} do
      {conn, _project} = with_login_and_project(conn)
      {:ok, foreign} = Projects.create_project(insert!(:user).id, %{name: "Foreign"})
      assert html_response(decide(conn, foreign.id), 400) =~ "choose a project"
      assert Repo.aggregate(Connection, :count) == 0
    end

    test "fits only the request that was shown to this person", %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      assert html_response(decide(conn, project.id, %{"request" => "forged"}), 400) =~ "expired"

      changes = %{"request" => %{"x" => "1"}}
      assert html_response(decide(conn, project.id, changes), 400) =~ "expired"

      other = insert!(:user)
      request = Phoenix.Token.sign(KeilaWeb.Endpoint, "mcp connection", %{user_id: other.id})
      assert html_response(decide(conn, project.id, %{"request" => request}), 400) =~ "expired"
    end
  end

  describe "a project that shares names (ADR 0043)" do
    setup %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      %{conn: conn, project: project}
    end

    defp share(project) do
      project.id
      |> Keila.ProjectSettings.get_or_new()
      |> Keila.ProjectSettings.Settings.assistant_changeset(
        "Example AI Ltd",
        DateTime.utc_now(:second)
      )
      |> Repo.insert_or_update!()
    end

    test "is named on the page", %{conn: conn, project: project} do
      body = conn |> authorize() |> html_response(200)
      assert body =~ "no lists of people"
      refute body =~ "mcp-personal-note"

      share(project)
      body = conn |> authorize() |> html_response(200)
      refute body =~ "no lists of people"
      assert body =~ "mcp-personal-note"
      assert {@return_to, %{"code" => _}} = conn |> decide(project.id) |> answer()
    end

    test "is not connected without that note", %{conn: conn, project: project} do
      request = conn |> authorize() |> signed_request()
      share(project)
      page = decide(conn, project.id, %{"request" => request})
      assert html_response(page, 400) =~ "now shares names"
      assert Repo.aggregate(Connection, :count) == 0
    end
  end

  describe "tokens" do
    setup %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      %{conn: conn, project: project, user: conn.assigns.current_user}
    end

    test "open the interface for the chosen project", %{conn: conn, project: project} do
      response = conn |> code(project.id) |> exchange()
      assert get_resp_header(response, "cache-control") == ["no-store"]
      tokens = json_response(response, 200)
      assert %{"token_type" => "Bearer", "expires_in" => 3600, "scope" => "read"} = tokens
      assert "list_groups" in tools(tokens["access_token"])

      # Not for the REST API, and the refresh token is not an access token
      api = build_conn() |> put_req_header("authorization", "Bearer #{tokens["access_token"]}")
      assert get(api, "/api/v1/contacts").status in [401, 403]
      assert mcp(tokens["refresh_token"], "tools/list").status == 401
    end

    test "need the right verifier, client, address and resource", %{conn: conn, project: project} do
      code = code(conn, project.id)

      for changes <- [
            %{"code_verifier" => String.duplicate("x", 50)},
            %{"code_verifier" => ""},
            %{"client_id" => "https://assistant.example/other"},
            %{"redirect_uri" => "http://localhost/callback"}
          ],
          do: assert(json_response(exchange(code, changes), 400) == %{"error" => "invalid_grant"})

      assert json_response(exchange(code, %{"resource" => "https://other.example"}), 400) ==
               %{"error" => "invalid_target"}

      assert json_response(exchange(code), 200)
    end

    test "end when a code is used twice", %{conn: conn, project: project} do
      code = code(conn, project.id)
      tokens = json_response(exchange(code), 200)
      assert json_response(exchange(code), 400) == %{"error" => "invalid_grant"}
      assert mcp(tokens["access_token"], "tools/list").status == 401
      assert json_response(refresh(tokens["refresh_token"]), 400)
    end

    test "are not issued for a code after two minutes", %{conn: conn, project: project} do
      code = code(conn, project.id)
      past = DateTime.add(DateTime.utc_now(:second), -1)
      Repo.update_all(from(t in Token, where: t.scope == "mcp.code"), set: [expires_at: past])
      assert json_response(exchange(code), 400) == %{"error" => "invalid_grant"}
    end

    test "are replaced by the refresh token", %{conn: conn, project: project} do
      first = connect_client(conn, project)
      second = json_response(refresh(first["refresh_token"]), 200)
      assert second["refresh_token"] != first["refresh_token"]
      assert tools(second["access_token"]) != []

      # Twice at the same time: refused, but the connection stays
      assert json_response(refresh(first["refresh_token"]), 400) == %{"error" => "invalid_grant"}
      assert tools(second["access_token"]) != []

      # Later: somebody else has it
      for token <- Repo.all(from(t in Token, where: t.scope == "mcp.refresh")),
          used_at = token.data["used_at"] do
        token
        |> Ecto.Changeset.change(data: %{token.data | "used_at" => used_at - 31})
        |> Repo.update!()
      end

      assert json_response(refresh(first["refresh_token"]), 400)
      assert mcp(second["access_token"], "tools/list").status == 401
      assert Repo.aggregate(Connection, :count) == 0
    end

    test "are not refreshed for another client", %{conn: conn, project: project} do
      tokens = connect_client(conn, project)
      assert json_response(refresh(tokens["refresh_token"], %{"client_id" => "x"}), 400)
      assert json_response(refresh(tokens["refresh_token"]), 200)
    end

    test "that expired are answered with 401 and never with 429", %{conn: conn, project: project} do
      tokens = connect_client(conn, project)
      past = DateTime.add(DateTime.utc_now(:second), -1)
      Repo.update_all(from(t in Token, where: t.scope == "mcp.access"), set: [expires_at: past])

      for _ <- 1..25 do
        conn = mcp(tokens["access_token"], "tools/list")
        assert conn.status == 401
        assert [header] = get_resp_header(conn, "www-authenticate")
        assert header =~ ~s(error="invalid_token")
      end
    end

    test "follow the role at once", %{conn: conn, project: project, user: user} do
      token = connect_client(conn, project)["access_token"]
      set_role(project, user, :helper)
      assert "get_event" in tools(token)
      refute "list_groups" in tools(token)

      :ok = Roles.set_role(project, user.id, :reader)
      assert tools(token) == ~w(get_campaign list_campaigns list_events list_polls)

      result = mcp(token, "tools/call", %{"name" => "list_groups"}) |> json_response(200)
      assert result["result"]["isError"]
    end

    test "stop when the person leaves the project", %{conn: conn, project: project, user: user} do
      tokens = connect_client(conn, project)
      set_role(project, user, :reader)
      :ok = Roles.remove_member(project, user.id)
      assert mcp(tokens["access_token"], "tools/list").status == 401
      assert json_response(refresh(tokens["refresh_token"]), 400) == %{"error" => "invalid_grant"}
    end

    test "stop with a new password", %{conn: conn, project: project, user: user} do
      tokens = connect_client(conn, project)
      {:ok, _} = Auth.update_user_password(user.id, %{password: "AnotherLongPassword1"})
      assert mcp(tokens["access_token"], "tools/list").status == 401
      assert Repo.aggregate(Connection, :count) == 0
    end

    test "slow down only wrong ones", %{conn: conn, project: project} do
      code = code(conn, project.id)
      for _ <- 1..100, do: assert(refresh("wrong").status == 400)
      response = refresh("wrong")
      assert response.status == 429
      assert [_] = get_resp_header(response, "retry-after")
      assert %{"refresh_token" => token} = json_response(exchange(code), 200)
      assert json_response(refresh(token), 200)
    end

    test "are stored only as hashes", %{conn: conn, project: project} do
      tokens = connect_client(conn, project)
      stored = inspect(Repo.all(Token), limit: :infinity)
      refute stored =~ tokens["access_token"]
      refute stored =~ tokens["refresh_token"]
    end

    test "need a complete request in the body" do
      for {params, error} <- [
            {%{}, "invalid_request"},
            {%{"grant_type" => "client_credentials"}, "unsupported_grant_type"},
            {%{"grant_type" => "refresh_token"}, "invalid_request"},
            {%{"grant_type" => "authorization_code"}, "invalid_request"},
            {%{"grant_type" => "refresh_token", "refresh_token" => "%"}, "invalid_grant"},
            {%{"grant_type[]" => "x"}, "invalid_request"}
          ],
          do: assert(json_response(token(params), 400) == %{"error" => error})

      conn = post(build_conn(), "/oauth/token?grant_type=refresh_token&refresh_token=x")
      assert json_response(conn, 400) == %{"error" => "invalid_request"}
    end
  end

  describe "the lists" do
    setup %{conn: conn} do
      {conn, project} = with_login_and_project(conn)
      tokens = connect_client(conn, project)
      [connection] = Connections.list_for_project(project.id)
      %{conn: conn, project: project, token: tokens["access_token"], connection: connection}
    end

    test "end an own connection", %{conn: conn, token: token, connection: connection} do
      assert conn |> get("/account/assistants") |> html_response(200) =~ "Test Assistant"
      conn = post(conn, "/account/assistants/#{connection.id}/delete")
      assert redirected_to(conn) == "/account/assistants"
      assert mcp(token, "tools/list").status == 401
      assert Repo.aggregate(Token |> where([t], like(t.scope, "mcp.%")), :count) == 0
    end

    test "end a connection to the project", %{conn: conn, project: project} = context do
      path = "/projects/#{project.id}/api_keys"
      assert conn |> get(path) |> html_response(200) =~ "Test Assistant"
      conn = post(conn, "/projects/#{project.id}/assistants/#{context.connection.id}/delete")
      assert redirected_to(conn) == path
      assert mcp(context.token, "tools/list").status == 401
    end

    test "do not reach the connections of others", context do
      {:ok, other} = Projects.create_project(insert!(:user).id, %{name: "Other"})
      assert Connections.revoke_for_project(other.id, context.connection.id) == :ok
      assert Connections.revoke_for_user(insert!(:user).id, context.connection.id) == :ok
      assert Connections.revoke_for_project(context.project.id, "x") == :ok
      assert tools(context.token) != []
    end
  end

  test "the purge removes what has ended and keeps the rest", %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    kept = connect_client(conn, project)
    connect_client(conn, project)
    [ended, _] = Connections.list_for_project(project.id)
    long_ago = DateTime.add(DateTime.utc_now(:second), -8, :day)

    ended |> Ecto.Changeset.change(expires_at: long_ago) |> Repo.update!()

    from(t in Token, where: fragment("?->>'connection_id'", t.data) == ^ended.id)
    |> Repo.update_all(set: [expires_at: long_ago])

    assert Mcp.PurgeWorker.perform(%Oban.Job{}) == :ok
    assert length(Connections.list_for_project(project.id)) == 1
    assert Repo.aggregate(where(Token, [t], like(t.scope, "mcp.%")), :count) == 3
    assert tools(kept["access_token"]) != []
  end
end
