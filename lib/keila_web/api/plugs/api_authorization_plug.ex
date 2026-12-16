defmodule KeilaWeb.Api.Plugs.Authorization do
  @behaviour Plug
  import Plug.Conn
  alias Keila.Auth
  alias Keila.Projects

  def init(_), do: nil

  def call(conn, _) do
    with ["Bearer " <> api_key] <- get_req_header(conn, "authorization"),
         %Auth.Token{data: %{"project_id" => project_id}, user_id: user_id} = token <-
           Auth.find_api_key(api_key),
         project = %Projects.Project{} <-
           Projects.get_user_project(user_id, project_id),
         # Eventletter: a key acts for a responsible member only (ADR 0028)
         :responsible <- Keila.Roles.role(project.id, user_id),
         # Eventletter: and only what its rights allow (ADR 0034)
         :ok <-
           KeilaWeb.Api.Plugs.KeyRight.check(assign(conn, :current_project, project), token) do
      conn
      |> assign(:current_project, project)
      # Eventletter: the key's user, for the event history (ADR 0012)
      |> assign(:current_api_user_id, user_id)
    else
      {:missing_right, right} -> conn |> KeilaWeb.Api.Errors.send_missing_right(right) |> halt()
      _ -> conn |> KeilaWeb.Api.Errors.send_403() |> halt()
    end
  end
end
