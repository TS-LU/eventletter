defmodule KeilaWeb.EventParticipantFilterTest do
  use KeilaWeb.ConnCase

  alias Keila.Events
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {u1, _u2} = with_seed()
    {conn, project} = with_login_and_project(conn, user: u1)
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Board meeting",
        "starts_at" => ~U[2099-03-02 18:30:00Z],
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in",
        "sender_id" => sender.id
      })

    contacts =
      for {first, email} <- [
            {"Anna", "anna@example.org"},
            {"Ben", "ben@example.org"},
            {"Cleo", "cleo@example.org"}
          ] do
        insert!(:contact,
          project_id: project.id,
          first_name: first,
          last_name: "Example",
          email: email
        )
      end

    {:ok, 3} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    {:ok, 3} = Events.send_invitations(event, :system)
    [anna, ben, _cleo] = Events.get_event_participants(event)
    {:ok, _} = Events.reply(anna, :accept)
    {:ok, _} = Events.reply(ben, :decline)

    %{conn: conn, project: project, event: event}
  end

  defp names(body),
    do: Enum.filter(["anna@example.org", "ben@example.org", "cleo@example.org"], &(body =~ &1))

  test "counters filter the list by reply", %{conn: conn, project: project, event: event} do
    path = &Routes.event_path(conn, :show, project.id, event.id, &1)

    assert names(html_response(get(conn, path.([])), 200)) |> length() == 3

    body = html_response(get(conn, path.(filter: "accepted")), 200)
    assert names(body) == ["anna@example.org"]
    assert body =~ "Shown: 1 of 3"

    assert names(html_response(get(conn, path.(filter: "pending")), 200)) == ["cleo@example.org"]

    # Unknown filters show everybody.
    assert names(html_response(get(conn, path.(filter: "bogus")), 200)) |> length() == 3
  end

  test "search by name or email", %{conn: conn, project: project, event: event} do
    path = &Routes.event_path(conn, :show, project.id, event.id, &1)

    assert names(html_response(get(conn, path.(q: "ben")), 200)) == ["ben@example.org"]
    assert names(html_response(get(conn, path.(q: "CLEO@")), 200)) == ["cleo@example.org"]
    assert html_response(get(conn, path.(q: "nobody")), 200) =~ "Nobody matches."
  end

  test "row actions are in a More menu", %{conn: conn, project: project, event: event} do
    body = html_response(get(conn, Routes.event_path(conn, :show, project.id, event.id)), 200)
    assert body =~ "<details class=\"relative\">"
    assert body =~ "More"
  end
end
