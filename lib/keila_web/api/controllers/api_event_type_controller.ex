defmodule KeilaWeb.ApiEventTypeController do
  @moduledoc """
  REST API for event types (ADR 0012): list, show, create and update.
  """
  use KeilaWeb, :controller
  use OpenApiSpex.ControllerSpecs
  alias Keila.Events
  alias Keila.Events.EventType
  alias KeilaWeb.Api.Errors
  alias KeilaWeb.Api.Schemas

  plug KeilaWeb.Api.Plugs.Authorization
  plug KeilaWeb.Api.Plugs.Normalization
  plug :put_view, KeilaWeb.ApiEventView

  tags(["Event type"])

  operation(:index,
    summary: "Index event types",
    description: "Retrieve all event types of your project, sorted by name.",
    parameters: [],
    responses: [
      ok: {"Event type index response", "application/json", Schemas.EventsEventType.IndexResponse}
    ]
  )

  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params) do
    types = Events.get_project_types(project_id(conn))
    page = %Keila.Pagination{data: types, page: 0, page_count: 1, count: length(types)}
    render(conn, "event_types.json", %{event_types: page})
  end

  operation(:show,
    summary: "Show event type",
    parameters: [id: [in: :path, type: :string, description: "Event type ID"]],
    responses: [
      ok: {"Event type response", "application/json", Schemas.EventsEventType.Response}
    ]
  )

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{id: id}) do
    case Events.get_project_type(project_id(conn), id) do
      %EventType{} = type -> render(conn, "event_type.json", %{event_type: type})
      nil -> Errors.send_404(conn)
    end
  end

  operation(:create,
    summary: "Create event type",
    parameters: [],
    request_body: {"Event type params", "application/json", Schemas.EventsEventType.CreateParams},
    responses: [
      ok: {"Event type response", "application/json", Schemas.EventsEventType.Response}
    ]
  )

  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, _params) do
    case Events.create_type(project_id(conn), conn.body_params.data) do
      {:ok, type} -> render(conn, "event_type.json", %{event_type: type})
      {:error, changeset} -> Errors.send_changeset_error(conn, changeset)
    end
  end

  operation(:update,
    summary: "Update event type",
    description: "Changes apply to events created later; existing events keep their settings.",
    parameters: [id: [in: :path, type: :string, description: "Event type ID"]],
    request_body: {"Event type params", "application/json", Schemas.EventsEventType.UpdateParams},
    responses: [
      ok: {"Event type response", "application/json", Schemas.EventsEventType.Response}
    ]
  )

  @spec update(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def update(conn, %{id: id}) do
    with %EventType{} = type <- Events.get_project_type(project_id(conn), id) do
      case Events.update_type(type, conn.body_params.data) do
        {:ok, type} -> render(conn, "event_type.json", %{event_type: type})
        {:error, changeset} -> Errors.send_changeset_error(conn, changeset)
      end
    else
      nil -> Errors.send_404(conn)
    end
  end

  defp project_id(conn), do: conn.assigns.current_project.id
end
