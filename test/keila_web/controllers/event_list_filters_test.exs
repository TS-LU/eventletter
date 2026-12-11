defmodule KeilaWeb.EventListFiltersTest do
  use KeilaWeb.ConnCase

  alias Keila.Events
  alias Keila.Events.Recurring
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    %{conn: conn, project: project}
  end

  defp event!(project, title, days, attrs \\ %{}) do
    starts_at = DateTime.utc_now() |> DateTime.add(days * 86_400) |> DateTime.truncate(:second)

    {:ok, event} =
      Events.create_event(
        project.id,
        Map.merge(
          %{"title" => title, "starts_at" => starts_at, "time_zone" => "Europe/Luxembourg"},
          attrs
        )
      )

    event
  end

  defp list(conn, project, params \\ []) do
    conn |> get(Routes.event_path(conn, :index, project.id, params)) |> html_response(200)
  end

  defp titles(html) do
    Regex.scan(~r{<span class="text-lg text-white">([^<]+)</span>}, html)
    |> Enum.map(fn [_, title] -> String.trim(title) end)
  end

  test "period, type, status and title filters", %{conn: conn, project: project} do
    {:ok, meeting} = Events.create_type(project.id, %{"name" => "Meeting"})
    event!(project, "Board meeting", 3, %{"type_id" => meeting.id})
    event!(project, "Summer party", 40)
    event!(project, "Old meeting", -10, %{"type_id" => meeting.id})
    archived = event!(project, "Archived party", 5)
    {:ok, _} = Events.archive_event(archived, {:user, 1})

    assert titles(list(conn, project)) == ["Board meeting", "Summer party"]
    assert titles(list(conn, project, period: "past")) == ["Old meeting"]

    assert titles(list(conn, project, period: "all", type: meeting.id)) ==
             ["Board meeting", "Old meeting"]

    assert titles(list(conn, project, state: "archived")) == ["Archived party"]
    assert titles(list(conn, project, q: "party")) == ["Summer party"]

    html = list(conn, project, q: "nothing like this")
    assert html =~ "No events match these filters."
    assert html =~ ~s|data-test="reset-filters"|
  end

  test "types and series of other projects are ignored", %{conn: conn, project: project} do
    event!(project, "Own event", 3)
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    {:ok, foreign_type} = Events.create_type(other.id, %{"name" => "Foreign"})
    foreign = event!(other, "Foreign event", 3)
    {:ok, foreign_series} = Recurring.create_series(foreign, %{"frequency" => "weekly"})

    html = list(conn, project, type: foreign_type.id, series: foreign_series.id)
    assert titles(html) == ["Own event"]
    refute html =~ "Foreign"
    refute html =~ ~s|data-test="reset-filters"|
  end

  test "series filter and grouping by month", %{conn: conn, project: project} do
    source = event!(project, "Weekly training", 2)
    {:ok, series} = Recurring.create_series(source, %{"frequency" => "weekly"})
    event!(project, "Single event", 1)

    html = list(conn, project, series: series.id)
    shown = titles(html)
    assert shown != []
    assert Enum.all?(shown, &(&1 == "Weekly training"))
    assert html =~ ~r{<h2\s+id="month-0"}
  end
end
