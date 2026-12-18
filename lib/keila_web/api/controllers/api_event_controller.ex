defmodule KeilaWeb.ApiEventController do
  @moduledoc """
  REST API for events (ADR 0012): list, show, create and update. Nothing is
  sent: events are created as drafts, and invitations and updates are sent
  from the web interface after the check.
  """
  use KeilaWeb, :controller
  use OpenApiSpex.ControllerSpecs
  alias Keila.Events
  alias Keila.Events.Event
  alias KeilaWeb.Api.Errors
  alias KeilaWeb.Api.Schemas

  plug KeilaWeb.Api.Plugs.Authorization
  plug KeilaWeb.Api.Plugs.Normalization

  tags(["Event"])

  operation(:index,
    summary: "Index events",
    description: "Retrieve the events of your project.",
    parameters: [
      period: [
        in: :query,
        schema: %OpenApiSpex.Schema{type: :string, enum: ["upcoming", "past", "all"]},
        description: "`upcoming` (default, soonest first), `past` or `all` (latest first)"
      ],
      include_archived: [
        in: :query,
        type: :boolean,
        description: "Include archived events (default false)"
      ]
    ],
    responses: [
      ok: {"Event index response", "application/json", Schemas.EventsEvent.IndexResponse}
    ]
  )

  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, params) do
    period =
      case params[:period] do
        "past" -> :past
        "all" -> :all
        _ -> :upcoming
      end

    events =
      Events.get_project_events(project_id(conn),
        period: period,
        include_archived: params[:include_archived] == true
      )

    page = %Keila.Pagination{data: events, page: 0, page_count: 1, count: length(events)}
    render(conn, "events.json", %{events: page})
  end

  operation(:show,
    summary: "Show event",
    parameters: [id: [in: :path, type: :string, description: "Event ID"]],
    responses: [
      ok: {"Event response", "application/json", Schemas.EventsEvent.Response}
    ]
  )

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, %{id: id}) do
    case Events.get_project_event(project_id(conn), id) do
      %Event{} = event -> render(conn, "event.json", %{event: event})
      nil -> Errors.send_404(conn)
    end
  end

  operation(:create,
    summary: "Create event",
    description:
      "Creates a draft event. With `type_id`, the type's defaults fill the fields that are not given. Nothing is sent.",
    parameters: [],
    request_body: {"Event params", "application/json", Schemas.EventsEvent.CreateParams},
    responses: [
      ok: {"Event response", "application/json", Schemas.EventsEvent.Response}
    ]
  )

  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, _params) do
    case Events.create_event(project_id(conn), conn.body_params.data) do
      {:ok, event} -> render(conn, "event.json", %{event: event})
      {:error, changeset} -> Errors.send_changeset_error(conn, changeset)
    end
  end

  operation(:update,
    summary: "Update event",
    description:
      "Changes an event. Nothing is sent: after invitations went out, the organiser sends the update from the event page.",
    parameters: [id: [in: :path, type: :string, description: "Event ID"]],
    request_body: {"Event params", "application/json", Schemas.EventsEvent.UpdateParams},
    responses: [
      ok: {"Event response", "application/json", Schemas.EventsEvent.Response}
    ]
  )

  @spec update(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def update(conn, %{id: id}) do
    with %Event{} = event <- Events.get_project_event(project_id(conn), id) do
      case Events.update_event(event, conn.body_params.data, actor(conn)) do
        {:ok, event} -> render(conn, "event.json", %{event: event})
        {:error, %Ecto.Changeset{} = changeset} -> Errors.send_changeset_error(conn, changeset)
        {:error, :capacity_exceeded} -> send_full(conn)
        {:error, _reason} -> send_closed(conn)
      end
    else
      nil -> Errors.send_404(conn)
    end
  end

  defp send_full(conn),
    do: send_bad_request(conn, "More places are taken than the new capacity allows")

  # Cancelled and archived events cannot be changed.
  defp send_closed(conn), do: send_bad_request(conn, "The event is cancelled or archived")

  defp send_bad_request(conn, title) do
    conn
    |> put_status(400)
    |> put_view(KeilaWeb.ApiErrorView)
    |> render("errors.json", %{errors: [[status: 400, title: title]]})
  end

  # Changes are recorded for the user who owns the API key (ADR 0012).
  defp actor(conn) do
    case conn.assigns[:current_api_user_id] do
      nil -> :system
      user_id -> {:user, user_id}
    end
  end

  defp project_id(conn), do: conn.assigns.current_project.id
end
