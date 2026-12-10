defmodule KeilaWeb.EventSeriesController do
  use KeilaWeb, :controller

  alias Keila.Events
  alias Keila.Events.{Recurring, Series}

  plug :load_event when action in [:new, :create, :skip, :apply]
  plug :load_series when action in [:show, :update]

  def new(conn, _params) do
    event = conn.assigns.event

    changeset =
      Ecto.Changeset.change(%Series{
        frequency: :weekly,
        first_date: Recurring.local_date(event),
        weekday_ordinal: Events.Recurrence.weekday_ordinal(Recurring.local_date(event))
      })

    render_form(conn, changeset)
  end

  def create(conn, %{"series" => params}) do
    event = conn.assigns.event

    case Recurring.create_series(event, blank_to_nil(params)) do
      {:ok, series} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Series created. The next dates are drafts."))
        |> redirect(to: series_path(conn, series))

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, changeset)

      {:error, _reason} ->
        conn
        |> put_flash(:error, dgettext("eventletter", "This event cannot be repeated."))
        |> redirect(to: event_path(conn, event))
    end
  end

  def show(conn, _params) do
    series = conn.assigns.series
    render_show(conn, series, Ecto.Changeset.change(series))
  end

  def update(conn, %{"series" => params}) do
    series = conn.assigns.series

    case Recurring.update_series(series, blank_to_nil(params)) do
      {:ok, series} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Series saved."))
        |> redirect(to: series_path(conn, series))

      {:error, changeset} ->
        render_show(conn, series, changeset)
    end
  end

  def skip(conn, _params) do
    event = conn.assigns.event

    case Recurring.skip_occurrence(event, {:user, conn.assigns.current_user.id}) do
      {:ok, series} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Date skipped."))
        |> redirect(to: series_path(conn, series))

      {:error, _reason} ->
        redirect(conn, to: event_path(conn, event))
    end
  end

  def apply(conn, params) do
    event = conn.assigns.event
    update_invited? = params["update_invited"] == "true"

    case Recurring.apply_to_following(event, {:user, conn.assigns.current_user.id},
           update_invited: update_invited?
         ) do
      {:ok, count} ->
        conn
        |> put_flash(
          :info,
          dngettext(
            "eventletter",
            "1 following date was changed.",
            "%{count} following dates were changed.",
            count
          )
        )
        |> redirect(to: series_path(conn, %Series{id: event.series_id}))

      {:error, _reason} ->
        redirect(conn, to: event_path(conn, event))
    end
  end

  defp render_form(conn, changeset) do
    conn
    |> assign(:changeset, changeset)
    |> put_meta(:title, dgettext("eventletter", "Repeat event"))
    |> render("new.html")
  end

  defp render_show(conn, series, changeset) do
    conn
    |> assign(:changeset, changeset)
    |> assign(:occurrences, Recurring.list_occurrences(series))
    |> assign(:to_send, Recurring.to_send(series) |> MapSet.new(& &1.id))
    |> assign(:source, Recurring.get_source(series))
    |> put_meta(:title, dgettext("eventletter", "Series"))
    |> render("show.html")
  end

  # Empty form fields mean "not set" (no end date, no count).
  defp blank_to_nil(params) do
    Map.new(params, fn {key, value} -> {key, if(value == "", do: nil, else: value)} end)
  end

  defp load_event(conn, _opts) do
    case Events.get_project_event(conn.assigns.current_project.id, conn.path_params["id"]) do
      nil -> raise KeilaWeb.NotFoundError
      event -> assign(conn, :event, event)
    end
  end

  defp load_series(conn, _opts) do
    project_id = conn.assigns.current_project.id

    case Recurring.get_project_series(project_id, conn.path_params["series_id"]) do
      nil -> raise KeilaWeb.NotFoundError
      series -> assign(conn, :series, series)
    end
  end

  defp series_path(conn, series),
    do: Routes.event_series_path(conn, :show, conn.assigns.current_project.id, series.id)

  defp event_path(conn, event),
    do: Routes.event_path(conn, :show, conn.assigns.current_project.id, event.id)
end
