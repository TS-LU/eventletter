defmodule KeilaWeb.PollRosterControllerTest do
  use KeilaWeb.ConnCase, async: false

  alias Keila.Polls

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    contact = insert!(:contact, project_id: project.id, first_name: "Ada", last_name: "Baker")

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "kind" => "helpers",
        "title" => "Summer party",
        "options" => [
          %{"label" => "Cake stall", "starts_at" => "2030-06-01T14:00:00Z", "capacity" => "3"}
        ]
      })

    {:ok, _} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [participant] = Polls.get_poll_participants(poll)
    [option] = poll.options
    {:ok, _} = Polls.answer_all(participant, %{to_string(option.id) => "yes"})

    %{conn: conn, project: project, poll: poll, user: user}
  end

  test "prints shifts with names and free places", %{conn: conn, project: project, poll: poll} do
    html = conn |> get(Routes.poll_path(conn, :roster, project.id, poll.id)) |> html_response(200)

    assert html =~ "Cake stall"
    assert html =~ "Ada Baker"
    assert html =~ "(1/3)"
    assert length(String.split(html, "<li")) == 4
  end

  test "is not kept by the browser", %{conn: conn, project: project, poll: poll} do
    conn = get(conn, Routes.poll_path(conn, :roster, project.id, poll.id))

    assert get_resp_header(conn, "cache-control") == ["no-store"]
  end

  test "opens for helpers and not for readers", context do
    %{conn: conn, project: project, poll: poll} = context
    user_id = context.user.id
    other = insert!(:activated_user)
    :ok = Keila.Roles.add_member(project, other.email, :responsible)
    path = Routes.poll_path(conn, :roster, project.id, poll.id)

    :ok = Keila.Roles.set_role(project, user_id, :helper)
    assert get(conn, path).status == 200

    :ok = Keila.Roles.set_role(project, user_id, :reader)
    assert get(conn, path).status == 403
  end

  test "is only for helper lists", %{conn: conn, project: project} do
    {:ok, poll} = Polls.create_poll(project.id, %{"title" => "Dates"})

    conn = get(conn, Routes.poll_path(conn, :roster, project.id, poll.id))

    assert redirected_to(conn) == Routes.poll_path(conn, :show, project.id, poll.id)
  end
end
