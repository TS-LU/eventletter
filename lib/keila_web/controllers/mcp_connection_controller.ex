defmodule KeilaWeb.McpConnectionController do
  @moduledoc """
  Pages for connected AI assistants (ADR 0042): the page on which a person
  agrees to a connection, and the list of connections.

  The request of the client is checked once. What was checked travels signed
  through the form, so that the answer always fits what the person has seen.
  """
  use KeilaWeb, :controller
  alias Keila.{Mcp, Projects, ProjectSettings, Roles}
  alias Keila.InstanceKeys.RateWindow
  alias Keila.Mcp.{Client, Connections, PersonalData}
  alias KeilaWeb.Mcp.OauthController

  plug :require_enabled
  plug :protect when action in [:new, :create]

  @salt "mcp connection"
  @max_age 900
  @fetches 30
  @fetch_window 600

  def new(conn, params) do
    with :ok <- within_limit(conn),
         {:ok, client} <- Client.fetch(params["client_id"]),
         {:redirect, true} <-
           {:redirect, Client.redirect_allowed?(client, params["redirect_uri"])} do
      state = if is_binary(params["state"]), do: params["state"]

      request = %{
        user_id: conn.assigns.current_user.id,
        client_id: client.id,
        client_name: client.name,
        redirect_uri: params["redirect_uri"],
        state: state,
        code_challenge: params["code_challenge"]
      }

      case check(params) do
        :ok -> render_new(conn, 200, request)
        {:error, error} -> answer(conn, request, %{"error" => error})
      end
    else
      # Never send anybody to an address that was not checked
      {:redirect, false} -> render_error(conn, 400, :invalid)
      {:error, reason} -> render_error(conn, 400, reason)
    end
  end

  defp check(params) do
    cond do
      params["response_type"] != "code" ->
        {:error, "unsupported_response_type"}

      params["code_challenge_method"] != "S256" ->
        {:error, "invalid_request"}

      not challenge?(params["code_challenge"]) ->
        {:error, "invalid_request"}

      params["resource"] not in [nil, OauthController.resource_url()] ->
        {:error, "invalid_target"}

      true ->
        :ok
    end
  end

  defp challenge?(value), do: is_binary(value) and value =~ ~r/\A[A-Za-z0-9\-_]{43}\z/

  def create(conn, params) do
    user = conn.assigns.current_user

    request = if is_binary(params["request"]), do: params["request"]

    case Phoenix.Token.verify(conn, @salt, request, max_age: @max_age) do
      {:ok, %{user_id: user_id} = request} when user_id == user.id ->
        if params["decision"] == "allow",
          do: allow(conn, request, params),
          else: answer(conn, request, %{"error" => "access_denied"})

      _ ->
        render_error(conn, 400, :expired)
    end
  end

  # The connection outlives the session, so it asks for the password again,
  # like a new API key (ADR 0034).
  defp allow(conn, request, params) do
    user = conn.assigns.current_user
    project_id = params["project_id"]

    with {:project, true} <- {:project, Enum.any?(projects(user), &(&1.id == project_id))},
         :ok <- KeilaWeb.StepUp.confirm(user, params["step_up"]),
         {:ok, code} <- grant(user, project_id, request) do
      answer(conn, request, %{"code" => code})
    else
      {:error, _field, message} ->
        conn
        |> assign(:step_up_error, message)
        |> assign(:project_id, project_id)
        |> render_new(400, request)

      # Switched on while the page was open: the page now says so
      {:error, :not_told} ->
        conn
        |> assign(
          :project_error,
          dgettext("eventletter", "This project now shares names. Please read the note above.")
        )
        |> assign(:project_id, project_id)
        |> render_new(400, request)

      _ ->
        conn
        |> assign(:project_error, dgettext("eventletter", "Please choose a project."))
        |> render_new(400, request)
    end
  end

  # Under the lock with which names are switched on, so that a connection is
  # either agreed to with the note or older than the switch
  defp grant(user, project_id, request) do
    ProjectSettings.locked(project_id, fn ->
      if project_id in request.personal or not shares_names?(project_id),
        do: Connections.grant(user.id, project_id, request),
        else: {:error, :not_told}
    end)
  end

  # Also while it is locked or not allowed by the operator, because that can
  # end during the connection
  defp shares_names?(project_id), do: PersonalData.switched_on?(project_id)

  # Back to the client, with the issuer (RFC 9207)
  defp answer(conn, request, params) do
    params = Map.put(params, "iss", OauthController.issuer())
    params = if request.state, do: Map.put(params, "state", request.state), else: params
    uri = request.redirect_uri |> URI.parse() |> URI.append_query(URI.encode_query(params))

    conn |> put_status(303) |> redirect(external: URI.to_string(uri))
  end

  defp render_new(conn, status, request) do
    projects = projects(conn.assigns.current_user)
    personal = Enum.filter(projects, &shares_names?(&1.id))
    request = Map.put(request, :personal, Enum.map(personal, & &1.id))

    conn
    |> put_status(status)
    |> put_meta(:title, dgettext("eventletter", "Connect an AI assistant"))
    |> assign(:projects, projects)
    |> assign(:personal_projects, personal)
    |> assign(:client_name, request.client_name)
    |> assign(:client_host, URI.parse(request.client_id).host)
    |> assign(:redirect_host, URI.parse(request.redirect_uri).host)
    |> assign(:local?, Client.local?(request.redirect_uri))
    |> assign(:request, Phoenix.Token.sign(conn, @salt, request))
    |> render("new.html")
  end

  defp render_error(conn, status, reason) do
    conn
    |> put_status(status)
    |> put_meta(:title, dgettext("eventletter", "Connect an AI assistant"))
    |> assign(:reason, reason)
    |> render("error.html")
  end

  defp projects(user) do
    user.id
    |> Projects.get_user_projects()
    |> Enum.filter(&Roles.allows?(Roles.role(&1.id, user.id), :view))
    |> Enum.sort_by(&String.downcase(&1.name))
  end

  def index(conn, _params) do
    conn
    |> put_meta(:title, dgettext("eventletter", "Connected AI assistants"))
    |> assign(:connections, Connections.list_for_user(conn.assigns.current_user.id))
    |> render("index.html")
  end

  def delete(conn, %{"id" => id}) do
    Connections.revoke_for_user(conn.assigns.current_user.id, id)
    conn |> put_disconnected() |> redirect(to: ~p"/account/assistants")
  end

  def delete_from_project(conn, %{"id" => id}) do
    project_id = conn.assigns.current_project.id
    Connections.revoke_for_project(project_id, id)

    conn
    |> put_disconnected()
    |> redirect(to: Routes.api_key_path(conn, :index, project_id))
  end

  defp put_disconnected(conn),
    do: put_flash(conn, :info, dgettext("eventletter", "The assistant is disconnected."))

  defp within_limit(conn) do
    if RateWindow.hit({:mcp_client, conn.assigns.current_user.id}, @fetch_window) > @fetches,
      do: {:error, :unavailable},
      else: :ok
  end

  # Not inside of another page, not in a cache, and no address in the referrer
  defp protect(conn, _opts) do
    conn
    |> put_resp_header("content-security-policy", "frame-ancestors 'none'")
    |> put_resp_header("x-frame-options", "DENY")
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_header("referrer-policy", "no-referrer")
  end

  # Connections can still be ended after the interface was switched off
  defp require_enabled(conn, _opts) do
    if Mcp.enabled?() or action_name(conn) in [:delete, :delete_from_project],
      do: conn,
      else: conn |> render_not_found() |> halt()
  end

  defp render_not_found(conn) do
    conn
    |> put_status(404)
    |> put_root_layout(false)
    |> put_layout(false)
    |> put_view(KeilaWeb.ErrorView)
    |> render("404.html")
  end
end
