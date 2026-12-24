defmodule KeilaWeb.ApiKeyController do
  use KeilaWeb, :controller
  alias Keila.Auth

  # Eventletter: AI assistants that members connected (ADR 0042)
  plug :put_connections when action in [:index, :create]

  def index(conn, _params) do
    tokens = Auth.get_user_project_api_keys(current_user(conn).id, current_project(conn).id)

    conn
    |> assign(:tokens, tokens)
    |> render("index.html")
  end

  def new(conn, _params) do
    conn
    |> render("new.html")
  end

  def create(conn, params) do
    # Eventletter: a key outlives the session and the password, so creating
    # one asks for the password again (ADR 0034)
    case KeilaWeb.StepUp.confirm(current_user(conn), params["step_up"]) do
      :ok ->
        create_key(conn, params)

      {:error, _field, message} ->
        conn |> put_status(400) |> assign(:step_up_error, message) |> render("new.html")
    end
  end

  defp create_key(conn, params) do
    name = params["api_key"]["name"]
    # Eventletter: rights chosen on the form (ADR 0034)
    rights = List.wrap(params["api_key"]["rights"])

    {:ok, token} =
      Auth.create_api_key(current_user(conn).id, current_project(conn).id, name, rights)

    tokens = Auth.get_user_project_api_keys(current_user(conn).id, current_project(conn).id)

    conn
    # The page with the key must not stay in a cache of the browser.
    |> put_resp_header("cache-control", "no-store")
    |> assign(:token, token)
    |> assign(:tokens, tokens)
    |> render("index.html")
  end

  def delete(conn, %{"id" => id}) do
    Auth.delete_project_api_key(current_project(conn).id, id)

    conn
    |> redirect(to: Routes.api_key_path(conn, :index, current_project(conn).id))
  end

  defp put_connections(conn, _opts),
    do:
      assign(conn, :connections, Keila.Mcp.Connections.list_for_project(current_project(conn).id))

  defp current_project(conn), do: conn.assigns.current_project
  defp current_user(conn), do: conn.assigns.current_user
end
