defmodule Keila.ProjectHomeTest do
  use KeilaWeb.ConnCase

  alias Keila.{Events, Polls, ProjectHome, Repo}

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    %{conn: conn, project: project}
  end

  test "an empty project has no next event and no activity", %{conn: conn, project: project} do
    assert ProjectHome.load(project.id) == %{next: nil, more_today: [], activity: []}

    html = conn |> get(Routes.project_path(conn, :show, project.id)) |> html_response(200)
    refute html =~ "evh-hero"
    refute html =~ "evh-activity"
    assert html =~ ~s|href="#{Routes.campaign_path(conn, :new, project.id)}"|
    assert html =~ ~s|href="#{Routes.event_path(conn, :new, project.id)}"|
    assert html =~ ~s|href="#{Routes.poll_path(conn, :new, project.id)}"|
  end

  test "the next event shows its replies", %{conn: conn, project: project} do
    event = event!(project, "Later", 20)
    next = event!(project, "Meeting", 5)
    [anna, ben] = for name <- ~w(Anna Ben), do: contact!(project, name)
    {:ok, _} = Events.add_participants(next, [anna.id, ben.id], :system)

    next |> Ecto.Changeset.change(state: :published, invitations_sent_at: now()) |> Repo.update!()

    [first | _] =
      next |> Events.get_event_participants() |> Enum.sort_by(&(&1.contact_id != anna.id))

    {:ok, _} = Events.reply(first, :accept)

    home = ProjectHome.load(project.id)
    assert home.next.event.id == next.id
    refute home.next.event.id == event.id
    assert %{total: 2, answered: 1} = home.next

    assert [%{kind: :event_reply, name: "Anna Example", state: :accepted, title: "Meeting"}] =
             home.activity

    html = conn |> get(Routes.project_path(conn, :show, project.id)) |> html_response(200)
    assert html =~ "1 of 2 have answered, 1 answer is missing."
    assert html =~ "Anna Example accepted “Meeting”"
  end

  test "sent campaigns appear with their subject, drafts do not", %{
    conn: conn,
    project: project
  } do
    sent = insert!(:mailings_campaign, project_id: project.id, subject: "News", sent_at: now())
    insert!(:mailings_campaign, project_id: project.id, subject: "Draft", sent_at: nil)

    assert [%{kind: :campaign_sent, id: id, subject: "News"}] = ProjectHome.activity(project.id)
    assert id == sent.id

    html = conn |> get(Routes.project_path(conn, :show, project.id)) |> html_response(200)
    assert html =~ "Campaign “News” sent"
    assert html =~ ~s|href="#{Routes.campaign_path(conn, :stats, project.id, sent.id)}"|
  end

  test "answers to a date poll are counted without names", %{project: project} do
    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Summer",
        "time_zone" => "Europe/Luxembourg",
        "anonymous" => true,
        "options" => [%{"starts_at" => in_days(30)}]
      })

    {:ok, poll} = Polls.open_poll(poll)
    contact = contact!(project, "Anna")

    Repo.insert!(%Keila.Polls.Participant{
      project_id: project.id,
      poll_id: poll.id,
      contact_id: contact.id,
      answered_at: now()
    })

    assert [entry] = ProjectHome.activity(project.id)
    assert %{kind: :poll_answers, title: "Summer", count: 1} = entry
    refute Map.has_key?(entry, :name)
  end

  defp contact!(project, first_name),
    do: insert!(:contact, project_id: project.id, first_name: first_name, last_name: "Example")

  defp event!(project, title, days) do
    {:ok, event} =
      Events.create_event(project.id, %{"title" => title, "starts_at" => in_days(days)})

    event
  end

  defp in_days(days), do: DateTime.add(now(), days * 86_400)
  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
