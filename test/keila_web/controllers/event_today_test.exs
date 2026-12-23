defmodule KeilaWeb.EventTodayTest do
  use KeilaWeb.ConnCase
  @moduletag :events

  alias Keila.{Events, ProjectHome, Repo, Roles}

  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    %{conn: conn, project: project, user: user}
  end

  defp event!(project, title, starts_at, attrs \\ %{}) do
    {:ok, event} =
      Events.create_event(project.id, %{"title" => title, "starts_at" => starts_at})

    event
    |> Ecto.Changeset.change(Map.merge(%{state: :published}, attrs))
    |> Repo.update!()
  end

  defp person!(event) do
    contact = insert!(:contact, project_id: event.project_id, first_name: "Anna")
    {:ok, 1} = Events.add_participants(event, [contact.id], :system)
  end

  defp titles(project, now),
    do: project.id |> Events.list_events_today(now) |> Enum.map(& &1.title)

  describe "what counts as today" do
    test "an evening that ends after midnight stays until its end", %{project: project} do
      # 22:00 to 01:00 in Luxembourg, which is UTC+2 in June.
      event!(project, "Party", ~U[2099-06-09 20:00:00Z], %{ends_at: ~U[2099-06-09 23:00:00Z]})

      assert titles(project, ~U[2099-06-09 22:30:00Z]) == ["Party"]
      assert titles(project, ~U[2099-06-09 23:30:00Z]) == []
    end

    test "running events of several days are included", %{project: project} do
      event!(project, "Camp", ~U[2099-06-08 08:00:00Z], %{ends_at: ~U[2099-06-12 16:00:00Z]})

      event!(project, "Fair", ~U[2099-06-07 22:00:00Z], %{
        all_day: true,
        ends_at: ~U[2099-06-09 22:00:00Z]
      })

      # The fair lasts from June 8 to June 10, both days included.
      assert titles(project, ~U[2099-06-10 18:00:00Z]) == ["Fair", "Camp"]
      assert titles(project, ~U[2099-06-11 10:00:00Z]) == ["Camp"]
    end

    test "without an end an event lasts until the end of its day", %{project: project} do
      event!(project, "Yesterday", ~U[2099-06-09 17:00:00Z])
      event!(project, "Morning", ~U[2099-06-10 07:00:00Z])

      assert titles(project, ~U[2099-06-10 20:00:00Z]) == ["Morning"]
    end

    test "the day is the one of the event's time zone", %{project: project} do
      # June 11, 09:00 in Auckland, while it is still June 10 in UTC.
      event!(project, "Far away", ~U[2099-06-10 21:00:00Z], %{time_zone: "Pacific/Auckland"})

      assert titles(project, ~U[2099-06-10 11:00:00Z]) == []
      assert titles(project, ~U[2099-06-10 13:00:00Z]) == ["Far away"]
    end

    test "drafts and cancelled events are never included", %{project: project} do
      event!(project, "Draft", ~U[2099-06-10 17:00:00Z], %{state: :draft})
      event!(project, "Cancelled", ~U[2099-06-10 18:00:00Z], %{state: :cancelled})

      assert titles(project, ~U[2099-06-10 10:00:00Z]) == []
    end
  end

  describe "the featured event" do
    test "is the running one, else the next one of the day", %{project: project} do
      event!(project, "Lunch", ~U[2099-06-10 10:00:00Z], %{ends_at: ~U[2099-06-10 12:00:00Z]})
      event!(project, "Concert", ~U[2099-06-10 17:00:00Z])

      before = ProjectHome.load(project.id, ~U[2099-06-10 08:00:00Z])
      during = ProjectHome.load(project.id, ~U[2099-06-10 11:00:00Z])
      between = ProjectHome.load(project.id, ~U[2099-06-10 13:00:00Z])

      assert before.next.event.title == "Lunch"
      assert during.next.event.title == "Lunch"
      assert [%{event: %{title: "Concert"}}] = during.more_today
      assert between.next.event.title == "Concert"
      assert between.more_today == []
    end

    test "an event without an end does not hide a later one for the whole day", %{
      project: project
    } do
      event!(project, "Breakfast", ~U[2099-06-10 06:00:00Z])
      event!(project, "Concert", ~U[2099-06-10 17:00:00Z])

      assert ProjectHome.load(project.id, ~U[2099-06-10 07:00:00Z]).next.event.title ==
               "Breakfast"

      assert ProjectHome.load(project.id, ~U[2099-06-10 12:00:00Z]).next.event.title ==
               "Concert"
    end
  end

  describe "the start page" do
    # Running events, so that the result does not depend on the time of day.
    setup %{project: project} do
      now = DateTime.utc_now(:second)

      first =
        event!(project, "Workshop", DateTime.add(now, -2, :hour), %{
          ends_at: DateTime.add(now, 2, :hour)
        })

      second =
        event!(project, "Concert", DateTime.add(now, -1, :hour), %{
          ends_at: DateTime.add(now, 3, :hour)
        })

      %{first: first, second: second}
    end

    defp home(conn, project),
      do:
        conn
        |> get(Routes.project_path(conn, :show, project.id))
        |> html_response(200)
        |> Floki.parse_document!()

    test "leads to the attendance list on the day", %{
      conn: conn,
      project: project,
      first: first,
      second: second
    } do
      person!(second)

      html = home(conn, project)
      hero = Floki.find(html, ".evh-hero")

      assert Floki.text(Floki.find(hero, ".evh-hero__kicker")) =~ "Today"

      assert Floki.attribute(hero, "a.evh-hero__button--main", "href") ==
               [Routes.event_path(conn, :attendance, project.id, second.id)]

      # Nobody is on the list of the other one yet.
      assert Floki.attribute(hero, "a.evh-today__item", "href") ==
               [Routes.event_path(conn, :show, project.id, first.id)]
    end

    test "offers no attendance list without people on it", %{conn: conn, project: project} do
      refute conn |> home(project) |> Floki.raw_html() =~ "/attendance"
    end

    test "offers it to helpers, not to readers", %{
      conn: conn,
      project: project,
      user: user,
      second: second
    } do
      person!(second)
      other = insert!(:activated_user)
      :ok = Roles.add_member(project, other.email, :responsible)

      :ok = Roles.set_role(project, user.id, :helper)
      assert conn |> home(project) |> Floki.raw_html() =~ "/attendance"

      :ok = Roles.set_role(project, user.id, :reader)
      html = home(conn, project)
      refute Floki.raw_html(html) =~ "/attendance"
      assert Floki.text(Floki.find(html, "span.evh-today__item")) =~ "Workshop"
    end
  end

  describe "the attendance list" do
    test "counts who is still to be recorded and keeps names out of addresses", %{
      conn: conn,
      project: project
    } do
      event = event!(project, "Meeting", ~U[2099-06-10 17:00:00Z], %{reply_mode: :opt_out})

      ids =
        for name <- ~w(Anna Ben Carla),
            do: insert!(:contact, project_id: project.id, first_name: name).id

      {:ok, 3} = Events.add_participants(event, ids, :system)

      [anna, ben, _carla] =
        event
        |> Events.get_event_participants()
        |> Enum.sort_by(& &1.contact.first_name)

      {:ok, _} = Events.set_attendance(anna, :present, {:user, "test"})
      ben |> Ecto.Changeset.change(state: :declined) |> Repo.update!()

      html =
        conn
        |> get(Routes.event_path(conn, :attendance, project.id, event.id))
        |> html_response(200)
        |> Floki.parse_document!()

      # Anna is recorded, Ben has declined.
      assert html |> Floki.find("[data-attendance-open]") |> Floki.text() =~ "Still to record: 1"
      assert Floki.find(html, "li[data-open='true']") |> length() == 1

      assert Floki.find(html, "#p-#{anna.id} button[aria-pressed='true']") |> Floki.text() =~
               "Present"

      # The search is not part of any form, so it cannot end up in an address.
      assert Floki.find(html, "[data-attendance-search][name]") == []
      assert Floki.find(html, "label[for='attendance-search']") != []
    end
  end
end
