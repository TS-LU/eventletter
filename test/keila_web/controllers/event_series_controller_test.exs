defmodule KeilaWeb.EventSeriesControllerTest do
  use KeilaWeb.ConnCase
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Events
  alias Keila.Events.Recurring
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    sender = insert!(:mailings_sender, project_id: project.id)

    today = Date.utc_today()
    monday = Date.add(today, 7 + rem(8 - Date.day_of_week(today), 7))

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Comité",
        "starts_at" => DateTime.new!(monday, ~T[18:30:00], "Etc/UTC"),
        "time_zone" => "Europe/Luxembourg",
        "sender_id" => sender.id
      })

    %{conn: conn, project: project, event: event}
  end

  test "repeat an event, view and change the series", %{
    conn: conn,
    project: project,
    event: event
  } do
    html = conn |> get(Routes.event_path(conn, :show, project.id, event.id)) |> html_response(200)
    assert html =~ Routes.event_series_path(conn, :new, project.id, event.id)

    html =
      conn
      |> get(Routes.event_series_path(conn, :new, project.id, event.id))
      |> html_response(200)

    assert html =~ "Repeat event"

    conn2 =
      post(conn, Routes.event_series_path(conn, :create, project.id, event.id), %{
        "series" => %{
          "frequency" => "weekly",
          "interval" => "2",
          "until" => "",
          "count" => "",
          "horizon_days" => "60"
        }
      })

    assert "/projects/" <> _ = path = redirected_to(conn2)
    event = Events.get_event(event.id)
    assert path == Routes.event_series_path(conn, :show, project.id, event.series_id)

    html = conn |> get(path) |> html_response(200)
    assert html =~ "Every 2 weeks on Monday"
    assert html =~ "dates are ready to send"

    conn3 =
      put(conn, path, %{
        "series" => %{"frequency" => "weekly", "interval" => "1", "count" => "3"}
      })

    assert redirected_to(conn3) == path
    series = Recurring.get_series(event.series_id)
    assert length(Recurring.list_occurrences(series)) == 3

    html = conn |> get(path) |> html_response(200)
    assert html =~ "Every week on Monday, 3 dates"

    # Invalid rule renders the page with errors
    html = conn |> put(path, %{"series" => %{"interval" => "0"}}) |> html_response(200)
    assert html =~ "Rule"
  end

  test "skip a date and apply changes to the following dates", %{
    conn: conn,
    project: project,
    event: event
  } do
    {:ok, series} = Recurring.create_series(event, %{"frequency" => "weekly"})
    [first, second | _] = Recurring.list_occurrences(series)

    html =
      conn |> get(Routes.event_path(conn, :show, project.id, second.id)) |> html_response(200)

    assert html =~ "Skip this date"
    assert html =~ "Apply to following dates"

    conn2 = post(conn, Routes.event_series_path(conn, :skip, project.id, second.id))
    assert redirected_to(conn2) =~ "/series/"
    refute Events.get_event(second.id)

    {:ok, _} = Events.update_event(first, %{"location" => "Club house"}, {:user, "u"})
    conn3 = post(conn, Routes.event_series_path(conn, :apply, project.id, first.id))
    assert Phoenix.Flash.get(conn3.assigns.flash, :info) =~ "following dates were changed"

    assert series |> Recurring.list_occurrences() |> Enum.all?(&(&1.location == "Club house"))
  end

  test "series of other projects are not accessible", %{
    conn: conn,
    project: project,
    event: event
  } do
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))

    {:ok, other_event} =
      Events.create_event(other.id, %{
        "title" => "Other",
        "starts_at" => event.starts_at,
        "time_zone" => "Europe/Luxembourg"
      })

    {:ok, series} = Recurring.create_series(other_event, %{"frequency" => "weekly"})

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.event_series_path(conn, :show, project.id, series.id))
    end

    assert_raise KeilaWeb.NotFoundError, fn ->
      post(conn, Routes.event_series_path(conn, :skip, project.id, other_event.id))
    end
  end
end
