defmodule KeilaWeb.ProjectSearchController do
  @moduledoc """
  The search page of a project (ADR 0040).

  Events, polls and campaigns are only searched if the role of the person opens
  their list, and a result is only a link if the role opens its page.
  """
  use KeilaWeb, :controller
  alias Keila.ProjectSearch
  alias KeilaWeb.EventletterPermissions

  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, params) do
    project = conn.assigns.current_project
    query = ProjectSearch.clean(params["q"])
    status = ProjectSearch.status(query)

    lists =
      for kind <- ProjectSearch.kinds(),
          path = list_path(conn, kind, project.id),
          EventletterPermissions.open?(conn, path),
          do: {kind, path}

    results = ProjectSearch.search(project.id, query, Keyword.keys(lists))

    sections =
      for {kind, path} <- lists, section = results[kind], section && section.items != [] do
        %{kind: kind, list_path: path, items: section.items, more?: section.more?}
      end

    conn
    |> assign(:query, query)
    |> assign(:status, status)
    |> assign(:sections, sections)
    |> put_meta(:title, title(status, query))
    |> render("index.html")
  end

  defp title(:ok, query), do: dgettext("eventletter", "Search: %{query}", query: query)
  defp title(_status, _query), do: dpgettext("eventletter", "menu entry", "Search")

  defp list_path(conn, :events, project_id), do: Routes.event_path(conn, :index, project_id)
  defp list_path(conn, :polls, project_id), do: Routes.poll_path(conn, :index, project_id)

  defp list_path(conn, :campaigns, project_id),
    do: Routes.campaign_path(conn, :index, project_id)
end
