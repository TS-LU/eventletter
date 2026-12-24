defmodule KeilaWeb.Mcp.AuthPlug do
  @moduledoc """
  Guards the interface for AI assistants (ADR 0041).

  Without `MCP_ENABLED` the path answers 404. Otherwise a request needs the
  token of a connected assistant (ADR 0042) or the API key of a responsible
  member with the right to read, and stays below the limits. Requests from the
  pages of other websites are refused.
  Assigns `:current_project`, `:mcp_role` and `:mcp_access`: the id of the
  connection or key, its owner and when it was created.
  """

  @behaviour Plug
  import Plug.Conn
  alias Keila.{Auth, Mcp, Projects, Roles}
  alias Keila.InstanceKeys.RateWindow
  alias Keila.Mcp.Connections
  alias KeilaWeb.LoginBrake
  alias KeilaWeb.Mcp.OauthController

  @failures 20
  @failure_window 600

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    conn = put_resp_header(conn, "cache-control", "no-store")

    with :ok <- enabled(),
         :ok <- same_origin(conn),
         ip = LoginBrake.client_ip(conn) || LoginBrake.remote_address(conn),
         {:ok, access, project, role} <- authenticate(conn, ip),
         :ok <- within_limit(access.id) do
      conn
      |> assign(:current_project, project)
      |> assign(:mcp_access, access)
      |> assign(:mcp_role, role)
    else
      {:error, status, message, headers} -> refuse(conn, status, message, headers)
    end
  end

  defp enabled, do: if(Mcp.enabled?(), do: :ok, else: error(404, "Not found"))

  # Assistants call from their servers or from a program, without an `Origin`.
  # A browser sends one: refusing foreign pages prevents DNS rebinding.
  defp same_origin(conn) do
    case get_req_header(conn, "origin") do
      [] ->
        :ok

      origins ->
        if origins == [KeilaWeb.Endpoint.url()],
          do: :ok,
          else: error(403, "Requests from other websites are not allowed")
    end
  end

  # Returns what the access is counted by, the project and the role.
  defp authenticate(conn, ip) do
    with [authorization] <- get_req_header(conn, "authorization"),
         [scheme, key] <- String.split(authorization, " ", parts: 2),
         "bearer" <- String.downcase(scheme),
         key = String.trim(key),
         {:ok, access, project, role} <- find(key) do
      {:ok, access, project, role}
    else
      # Asking without a key is how clients find out that one is needed
      [] ->
        unauthorized()

      # Its owner is about to refresh it
      :expired ->
        unauthorized(~s(error="invalid_token", ))

      # Only wrong keys are slowed down. A valid key always works, because
      # behind a proxy that is not trusted all callers share one address.
      _ ->
        if RateWindow.hit({:mcp_refused, LoginBrake.network(ip)}, @failure_window) > @failures,
          do: too_many(@failure_window),
          else: unauthorized(~s(error="invalid_token", ))
    end
  end

  # An access token of a connected assistant (ADR 0042), or an API key
  defp find(key) do
    case Connections.find(key) do
      {:ok, connection, project, role} -> {:ok, access(connection), project, role}
      :expired -> :expired
      :error -> find_api_key(key)
    end
  end

  defp find_api_key(key) do
    with %Auth.Token{data: %{"project_id" => project_id}, user_id: user_id} = token <-
           Auth.find_api_key(key),
         %Projects.Project{} = project <- Projects.get_user_project(user_id, project_id),
         :responsible <- Roles.role(project.id, user_id),
         true <- "read" in Auth.ApiKeyRights.of(token) do
      {:ok, access(token), project, :responsible}
    else
      _ -> :error
    end
  end

  defp access(owned),
    do: %{id: owned.id, user_id: owned.user_id, connected_at: owned.inserted_at}

  # Tells the client where to sign in (RFC 9728)
  defp unauthorized(reason \\ "") do
    challenge =
      ~s(Bearer #{reason}resource_metadata="#{OauthController.resource_metadata_url()}", ) <>
        ~s(scope="#{OauthController.scope()}")

    error(401, "Sign in or use a valid API key", [{"www-authenticate", challenge}])
  end

  defp within_limit(id) do
    limit = Mcp.rate_limit_per_minute()

    if limit > 0 and RateWindow.hit({:mcp_key, id}, 60) > limit,
      do: too_many(60),
      else: :ok
  end

  defp too_many(window),
    do:
      error(429, "Too many requests", [
        {"retry-after", to_string(RateWindow.retry_after(window))}
      ])

  defp error(status, message, headers \\ []), do: {:error, status, message, headers}

  defp refuse(conn, status, message, headers) do
    body = %{"jsonrpc" => "2.0", "error" => %{"code" => -32_000, "message" => message}}

    headers
    |> Enum.reduce(conn, fn {name, value}, conn -> put_resp_header(conn, name, value) end)
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(body))
    |> halt()
  end
end
