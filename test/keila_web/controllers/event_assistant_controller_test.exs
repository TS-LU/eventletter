defmodule KeilaWeb.EventAssistantControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    sender = insert!(:mailings_sender, project_id: project.id)
    %{conn: conn, project: project, sender: sender}
  end

  @basics %{
    "title" => "Summer party",
    "starts_at_local" => "2027-07-10T18:00",
    "time_zone" => "Europe/Luxembourg",
    "location" => "Club house"
  }

  defp create(conn, project, params \\ @basics) do
    post(conn, Routes.event_assistant_path(conn, :create, project.id), %{"event" => params})
  end

  defp only_event(project) do
    [event] = Keila.Repo.all(Keila.Events.Event) |> Enum.filter(&(&1.project_id == project.id))
    event
  end

  defp save(conn, project, event, step, params) do
    put(conn, Routes.event_assistant_path(conn, :update, project.id, event.id, step), %{
      "event" => params
    })
  end

  defp path(conn, project, event, step),
    do: Routes.event_assistant_path(conn, :show, project.id, event.id, step)

  test "the first step creates a draft in the given time zone", %{conn: conn, project: project} do
    body = html_response(get(conn, Routes.event_assistant_path(conn, :new, project.id)), 200)
    assert body =~ "data-assistant-progress"

    conn1 = create(conn, project)
    event = only_event(project)

    assert redirected_to(conn1) == path(conn, project, event, "replies")
    assert event.state == :draft
    assert event.starts_at == ~U[2027-07-10 16:00:00Z]
    assert event.location == "Club house"
    refute event.invitations_sent_at
  end

  test "the first step keeps the online meeting and refuses a http link",
       %{conn: conn, project: project} do
    conn1 =
      create(conn, project, Map.put(@basics, "online_meeting_url", "http://meet.example.org"))

    assert html_response(conn1, 400) =~ "must be a complete link that starts with https://"

    create(conn, project, Map.put(@basics, "online_meeting_url", "https://meet.example.org"))
    event = only_event(project)
    assert event.online_meeting_url == "https://meet.example.org"

    review = html_response(get(conn, path(conn, project, event, "review")), 200)
    assert review =~ "https://meet.example.org"
  end

  test "a missing title is asked again", %{conn: conn, project: project} do
    conn1 = create(conn, project, Map.put(@basics, "title", ""))

    assert html_response(conn1, 400) =~ "data-assistant-progress"
  end

  test "replies, invitation and check", %{conn: conn, project: project, sender: sender} do
    create(conn, project)
    event = only_event(project)

    conn1 =
      save(conn, project, event, "replies", %{
        "reply_mode" => "explicit",
        "allow_maybe" => "true",
        "reply_deadline_days" => "3",
        "capacity" => "40"
      })

    assert redirected_to(conn1) == path(conn, project, event, "invitation")
    event = only_event(project)
    assert event.reply_deadline == ~U[2027-07-07 16:00:00Z]
    assert event.capacity == 40
    assert event.starts_at == ~U[2027-07-10 16:00:00Z]

    conn2 =
      save(conn, project, event, "invitation", %{
        "sender_id" => sender.id,
        "language" => "de",
        "invitation_text" => "Come along!"
      })

    assert redirected_to(conn2) == path(conn, project, event, "review")

    for step <- ~w(basics replies invitation review) do
      assert html_response(get(conn, path(conn, project, event, step)), 200)
    end

    review = html_response(get(conn, path(conn, project, event, "review")), 200)
    assert review =~ "Summer party"
    assert review =~ Routes.event_path(conn, :show, project.id, event.id)
  end

  test "a sender of another project is refused", %{conn: conn, project: project} do
    create(conn, project)
    event = only_event(project)
    user = insert!(:activated_user)
    {:ok, foreign} = Keila.Projects.create_project(user.id, params(:project))
    other = insert!(:mailings_sender, project_id: foreign.id)

    conn1 = save(conn, project, event, "invitation", %{"sender_id" => other.id})

    assert html_response(conn1, 400)
    refute only_event(project).sender_id == other.id
  end

  test "a template of another project is refused", %{conn: conn, project: project} do
    create(conn, project)
    event = only_event(project)
    user = insert!(:activated_user)
    {:ok, foreign} = Keila.Projects.create_project(user.id, params(:project))
    other = insert!(:template, project_id: foreign.id)

    conn1 = save(conn, project, event, "invitation", %{"template_id" => other.id})

    assert html_response(conn1, 400)
    refute only_event(project).template_id == other.id
  end

  test "an emptied field removes the deadline", %{conn: conn, project: project} do
    create(conn, project)
    event = only_event(project)
    save(conn, project, event, "replies", %{"reply_deadline_days" => "3"})
    save(conn, project, only_event(project), "replies", %{"reply_deadline_days" => ""})

    refute only_event(project).reply_deadline
  end

  test "an invited event is not changed", %{conn: conn, project: project} do
    create(conn, project)
    event = only_event(project)

    Ecto.Changeset.change(event, invitations_sent_at: ~U[2026-12-01 10:00:00Z])
    |> Keila.Repo.update!()

    conn1 = save(conn, project, event, "basics", Map.put(@basics, "title", "Changed"))

    assert redirected_to(conn1) == Routes.event_path(conn, :show, project.id, event.id)
    assert only_event(project).title == "Summer party"
  end

  test "an event of another project is not found", %{conn: conn, project: project} do
    create(conn, project)
    event = only_event(project)
    user = insert!(:activated_user)
    {:ok, foreign} = Keila.Projects.create_project(user.id, params(:project))

    assert_error_sent 404, fn -> get(conn, path(conn, foreign, event, "basics")) end
  end
end
