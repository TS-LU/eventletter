defmodule KeilaWeb.PollControllerTest do
  use KeilaWeb.ConnCase

  alias Keila.Polls
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {u1, u2} = with_seed()
    {conn, project} = with_login_and_project(conn, user: u1)
    sender = insert!(:mailings_sender, project_id: project.id)
    %{conn: conn, project: project, sender: sender, other_user: u2}
  end

  defp create_poll(conn, project, extra \\ %{}) do
    params =
      Map.merge(
        %{
          "title" => "Next board meeting",
          "time_zone" => "Europe/Luxembourg",
          "closes_at_local" => "2099-02-20T12:00",
          "options" => %{
            "0" => %{"date" => "2099-03-02", "start" => "19:30", "end" => "21:00"},
            "1" => %{"date" => "2099-03-03", "start" => "", "end" => ""},
            "2" => %{"date" => "", "start" => "", "end" => ""}
          }
        },
        extra
      )

    conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})
    assert "/projects/" <> _ = path = redirected_to(conn)
    Polls.get_project_poll(project.id, path |> String.split("/") |> List.last())
  end

  test "index, menu entry and new form", %{conn: conn, project: project} do
    body = conn |> get(Routes.poll_path(conn, :index, project.id)) |> html_response(200)
    assert body =~ "Date polls"
    assert body =~ "No polls here yet."

    body = conn |> get(Routes.poll_path(conn, :new, project.id)) |> html_response(200)
    assert body =~ ~s|name="poll[options][0][date]"|
  end

  test "creating a poll converts local dates to UTC", %{conn: conn, project: project} do
    poll = create_poll(conn, project)

    assert [first, second] = poll.options
    assert first.starts_at == ~U[2099-03-02 18:30:00Z]
    assert first.ends_at == ~U[2099-03-02 20:00:00Z]
    refute first.all_day
    assert second.all_day
    assert second.starts_at == ~U[2099-03-02 23:00:00Z]
    assert poll.closes_at == ~U[2099-02-20 11:00:00Z]

    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    assert body =~ "Next board meeting"
    assert body =~ "Open for answers"
  end

  test "an invalid date row shows the form again", %{conn: conn, project: project} do
    params = %{
      "title" => "Meeting",
      "time_zone" => "Europe/Luxembourg",
      "options" => %{"0" => %{"date" => "2099-03-02", "start" => "20:00", "end" => "19:00"}}
    }

    conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})
    assert html_response(conn, 200) =~ "the end must be after the start"
  end

  test "editing keeps the options and their answers", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    [contact] = insert_n!(:contact, 1, fn _ -> [project_id: project.id] end)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [participant] = Polls.get_poll_participants(poll)
    [first, second] = poll.options
    {:ok, _} = Polls.answer(participant, %{to_string(first.id) => "yes"})

    body = conn |> get(Routes.poll_path(conn, :edit, project.id, poll.id)) |> html_response(200)
    assert body =~ ~s|value="#{first.id}"|

    params = %{
      "title" => "Board meeting",
      "time_zone" => "Europe/Luxembourg",
      "options" => %{
        "0" => %{"id" => to_string(first.id), "date" => "2099-03-02", "start" => "19:30"},
        "1" => %{"id" => to_string(second.id), "date" => ""},
        "2" => %{"date" => "2099-03-05", "start" => "18:00"}
      }
    }

    conn = put(conn, Routes.poll_path(conn, :update, project.id, poll.id), %{"poll" => params})
    assert redirected_to(conn) =~ "/polls/"

    poll = Polls.get_poll(poll.id)
    assert poll.title == "Board meeting"
    assert [kept, added] = poll.options
    assert kept.id == first.id
    assert added.starts_at == ~U[2099-03-05 17:00:00Z]
    assert Polls.totals(poll)[to_string(first.id)].yes == 1
  end

  test "invite, open, close, create event and archive", %{
    conn: conn,
    project: project,
    sender: sender
  } do
    poll = create_poll(conn, project, %{"sender_id" => sender.id})
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    segment = insert!(:contacts_segment, project_id: project.id, filter: %{})

    body =
      conn
      |> get(Routes.poll_path(conn, :invite, project.id, poll.id),
        segment_ids: [segment.id],
        preview: "true"
      )
      |> html_response(200)

    assert body =~ "2 contacts will be added"

    conn2 =
      post(conn, Routes.poll_path(conn, :add_participants, project.id, poll.id), %{
        "contact_ids" => Enum.map(contacts, & &1.id)
      })

    assert redirected_to(conn2) =~ poll.id
    assert [p1, p2] = Polls.get_poll_participants(poll)

    conn |> post(Routes.poll_path(conn, :open, project.id, poll.id)) |> redirected_to()
    poll = Polls.get_poll(poll.id)
    assert poll.state == :open

    [first, second] = poll.options
    {:ok, _} = Polls.answer(p1, %{to_string(first.id) => "no", to_string(second.id) => "yes"})

    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    assert body =~ "poll-results"
    assert body =~ "✓"

    conn
    |> delete(Routes.poll_path(conn, :remove_participant, project.id, poll.id, p2.id))
    |> redirected_to()

    assert [_] = Polls.get_poll_participants(poll)

    conn
    |> post(Routes.poll_path(conn, :close, project.id, poll.id), %{"option_id" => second.id})
    |> redirected_to()

    poll = Polls.get_poll(poll.id)
    assert poll.state == :closed
    assert poll.chosen_option_id == second.id

    conn3 = post(conn, Routes.poll_path(conn, :create_event, project.id, poll.id))
    poll = Polls.get_poll(poll.id)
    assert poll.event_id
    assert redirected_to(conn3) == Routes.event_path(conn, :show, project.id, poll.event_id)

    conn |> post(Routes.poll_path(conn, :archive, project.id, poll.id)) |> redirected_to()
    assert Polls.get_poll(poll.id).state == :archived
  end

  test "deleting a draft", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    conn = delete(conn, Routes.poll_path(conn, :delete, project.id, poll.id))
    assert redirected_to(conn) == Routes.poll_path(conn, :index, project.id)
    assert is_nil(Polls.get_poll(poll.id))
  end

  test "polls of other projects are not found", %{
    conn: conn,
    project: project,
    other_user: other_user
  } do
    poll = create_poll(conn, project)
    {conn2, other} = with_login_and_project(build_conn(), user: other_user)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn2, Routes.poll_path(conn2, :show, other.id, poll.id))
    end

    assert_raise KeilaWeb.NotFoundError, fn ->
      post(conn2, Routes.poll_path(conn2, :close, other.id, poll.id))
    end
  end
end
