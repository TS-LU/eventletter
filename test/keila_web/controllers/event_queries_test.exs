defmodule KeilaWeb.EventQueriesTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  alias Keila.Events

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    %{conn: conn, project: project}
  end

  defp events!(project, n) do
    for i <- 1..n do
      {:ok, event} =
        Events.create_event(project.id, %{
          "title" => "Event #{i}",
          "starts_at" => ~U[2030-05-01 18:00:00Z],
          "time_zone" => "Etc/UTC"
        })

      contact = insert!(:contact, project_id: project.id)
      {:ok, _} = Events.add_participants(event, [contact.id], :system)
      event
    end
  end

  defp queries(conn, path) do
    test = self()
    handler = "event-list-#{inspect(test)}"

    :telemetry.attach(
      handler,
      [:keila, :repo, :query],
      fn _, _, _, _ -> if self() == test, do: send(test, :query) end,
      nil
    )

    conn |> get(path) |> html_response(200)
    :telemetry.detach(handler)
    count_messages(0)
  end

  defp count_messages(n) do
    receive do
      :query -> count_messages(n + 1)
    after
      0 -> n
    end
  end

  test "the event list needs the same number of queries for any number of events",
       %{conn: conn, project: project} do
    events!(project, 1)
    few = queries(conn, Routes.event_path(conn, :index, project.id))
    events!(project, 4)

    assert few > 0
    assert queries(conn, Routes.event_path(conn, :index, project.id)) == few
  end

  test "the counts of several events are kept apart", %{project: project} do
    [a, b] = events!(project, 2)

    assert %{total: 1, removed: 0, guests: 0} = Events.counts_by_event([a, b])[a.id]
    assert Events.counts_by_event([a, b])[b.id] == Events.counts(b)
  end
end
