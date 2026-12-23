defmodule KeilaWeb.EventAssistantController do
  @moduledoc """
  A new event in four steps (ADR 0022): what and when, replies, invitation,
  check.

  The first step creates the draft, every further step saves it. Inviting
  stays on the page of the event. Events with sent invitations are not
  changed here.
  """
  use KeilaWeb, :controller

  import Ecto.Changeset, only: [change: 1]

  alias Keila.{Events, Mailings, ProjectSettings, Templates}
  alias Keila.Events.Event
  alias KeilaWeb.EventView

  @steps ~w(basics replies invitation review)
  @basics ~w(title starts_at_local ends_at_local time_zone all_day location online_meeting_url)

  plug :authorize when action not in [:new, :create]

  @doc "The steps in their order."
  @spec steps() :: [String.t()]
  def steps, do: @steps

  def new(conn, _params) do
    project = current_project(conn)
    event = struct(%Event{}, ProjectSettings.appointment_defaults(project.id))
    render_basics(conn, change(event))
  end

  def create(conn, params) do
    project = current_project(conn)
    params = params["event"] || %{}
    defaults = ProjectSettings.appointment_defaults(project.id)
    type = Enum.find(Events.get_project_types(project.id), &(&1.id == params["type_id"]))

    attrs =
      params
      |> Map.take(["type_id" | @basics])
      # The event type wins over the settings of the project.
      |> Map.put("language", (type && type.language) || defaults[:language])
      |> Map.put("sender_id", (type && type.sender_id) || defaults[:sender_id])
      |> Map.reject(fn {_key, value} -> value in [nil, ""] end)
      |> EventView.parse_local_times()

    case Events.create_event(project.id, attrs) do
      {:ok, event} ->
        conn
        |> KeilaWeb.DossierPicker.save(:event, event)
        |> redirect(to: step_path(conn, event, "replies"))

      {:error, changeset} ->
        conn |> put_status(400) |> render_basics(changeset)
    end
  end

  def show(conn, %{"step" => step}) when step in @steps,
    do: render_step(conn, step, change(conn.assigns.event))

  def show(conn, _params),
    do: redirect(conn, to: step_path(conn, conn.assigns.event, "basics"))

  def update(conn, %{"step" => "basics", "event" => params}) do
    params =
      params
      |> Map.take(@basics)
      |> EventView.parse_local_times()

    save(conn, "basics", params, "replies")
  end

  def update(conn, %{"step" => "replies", "event" => params}) do
    event = conn.assigns.event

    params =
      params
      |> Map.take(["reply_mode", "allow_maybe", "reply_deadline_days", "capacity"])
      # The deadline counts back from the start of the event.
      |> Map.merge(%{"starts_at" => event.starts_at, "time_zone" => event.time_zone})
      |> EventView.parse_local_times()
      |> Map.delete("starts_at")
      |> clear_deadline(event)

    save(conn, "replies", params, "invitation")
  end

  def update(conn, %{"step" => "invitation", "event" => params}) do
    params = Map.take(params, ["sender_id", "language", "template_id", "invitation_text"])
    save(conn, "invitation", params, "review")
  end

  def update(conn, _params), do: show(conn, %{})

  # An emptied field removes a deadline that was shown as days. A deadline
  # given as a date in the full form is not shown here and stays.
  defp clear_deadline(%{"reply_deadline_days" => ""} = params, event) do
    if EventView.days_before(event, :reply_deadline),
      do: Map.put(params, "reply_deadline", nil),
      else: params
  end

  defp clear_deadline(params, _event), do: params

  defp save(conn, step, params, next) do
    case Events.update_event(conn.assigns.event, params, {:user, conn.assigns.current_user.id}) do
      {:ok, event} ->
        conn
        |> KeilaWeb.DossierPicker.save(:event, event)
        |> redirect(to: step_path(conn, event, next))

      {:error, %Ecto.Changeset{} = changeset} ->
        conn |> put_status(400) |> render_step(step, changeset)

      {:error, reason} ->
        conn
        |> put_flash(:error, EventView.error_message(reason))
        |> redirect(to: event_path(conn, conn.assigns.event))
    end
  end

  defp render_basics(conn, changeset) do
    conn
    |> put_meta(:title, dgettext("eventletter", "New event"))
    |> assign(:event, nil)
    |> assign(:changeset, changeset)
    |> assign(:types, Events.get_project_types(current_project(conn).id))
    |> render("basics.html")
  end

  defp render_step(conn, step, changeset) do
    project = current_project(conn)
    senders = Mailings.get_project_senders(project.id)

    conn
    |> put_meta(:title, dgettext("eventletter", "New event"))
    |> assign(:changeset, changeset)
    |> assign(:types, [])
    |> assign(:senders, senders)
    |> assign(:sender, Enum.find(senders, &(&1.id == conn.assigns.event.sender_id)))
    |> assign(:templates, Templates.get_project_templates(project.id))
    |> render("#{step}.html")
  end

  defp current_project(conn), do: conn.assigns.current_project

  defp step_path(conn, event, step),
    do: Routes.event_assistant_path(conn, :show, event.project_id, event.id, step)

  defp event_path(conn, event),
    do: Routes.event_path(conn, :show, event.project_id, event.id)

  defp authorize(conn, _opts) do
    case Events.get_project_event(current_project(conn).id, conn.path_params["id"]) do
      nil ->
        raise KeilaWeb.NotFoundError

      %Event{invitations_sent_at: nil, state: state} = event
      when state not in [:cancelled, :archived] ->
        assign(conn, :event, event)

      event ->
        conn |> redirect(to: event_path(conn, event)) |> halt()
    end
  end
end
