defmodule KeilaWeb.EventTabsTest do
  use KeilaWeb.ConnCase

  import Keila.EventsTestHelper

  alias Keila.Events
  alias KeilaWeb.EventView
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    %{conn: conn, project: project}
  end

  defp draft!(project) do
    starts_at = DateTime.utc_now() |> DateTime.add(7 * 86_400) |> DateTime.truncate(:second)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Spring cleaning",
        "starts_at" => starts_at,
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in",
        "description" => "Bring gloves."
      })

    event
  end

  defp page(conn, project, event, params \\ []) do
    conn
    |> get(Routes.event_path(conn, :show, project.id, event.id, params))
    |> html_response(200)
  end

  defp current_tab(html) do
    [_, tab] = Regex.run(~r/aria-current="page"[^>]*data-tab="(\w+)"/, html)
    tab
  end

  test "a draft opens on the overview with sending as main action", %{
    conn: conn,
    project: project
  } do
    event = draft!(project)
    html = page(conn, project, event)

    assert current_tab(html) == "overview"
    assert html =~ "Bring gloves."
    assert html =~ ~s|data-main-action="send_invitations"|
    assert html =~ ~s|aria-label="Sections of the event"|
    # Deleting a draft stays behind "More" with a confirmation.
    assert html =~ ~s|id="more-actions"|
    assert html =~ "Delete this draft?"
  end

  test "every tab can be opened, unknown tabs fall back", %{conn: conn, project: project} do
    {event, [participant]} = published_event!(project)

    assert current_tab(page(conn, project, event)) == "participants"

    for tab <- ~w(overview participants messages files history) do
      assert current_tab(page(conn, project, event, tab: tab)) == tab
    end

    assert current_tab(page(conn, project, event, tab: "nonsense")) == "participants"

    html = page(conn, project, event, tab: "participants")
    assert html =~ Keila.Repo.preload(participant, :contact).contact.email
    assert html =~ ~s|data-main-action="remind"|

    assert page(conn, project, event, tab: "files") =~ "Files sent with the emails"
    assert page(conn, project, event, tab: "messages") =~ "Reminders"
    assert page(conn, project, event, tab: "history") =~ "Invitations sent"
  end

  test "filters, search and actions return to the participants tab", %{
    conn: conn,
    project: project
  } do
    {event, [participant]} = published_event!(project)
    html = page(conn, project, event, tab: "overview")

    # The counters link into the participants tab.
    assert html =~ "tab=participants&amp;filter="

    # A filter without a tab opens the participants.
    assert current_tab(page(conn, project, event, filter: "pending")) == "participants"

    conn1 =
      post(
        conn,
        Routes.event_path(conn, :mark_delivery, project.id, event.id, participant.id),
        %{"failed" => "true"}
      )

    assert redirected_to(conn1) =~ "tab=participants"

    conn2 =
      post(conn, Routes.event_path(conn, :add_reminder, project.id, event.id), %{
        "reminder" => %{"offset_hours" => "24", "anchor" => "start"}
      })

    assert redirected_to(conn2) =~ "tab=messages"
  end

  test "a reminder to others does not acknowledge the venue change", context do
    %{conn: conn, project: project} = context
    {event, [first, _]} = published_event!(project, 2)
    {:ok, _} = Events.reply(first, :accept)
    {:ok, event} = Events.update_event(event, %{"location" => "Room B"}, :system)
    assert {:ok, 1} = Events.remind_now(event, :system)
    assert page(conn, project, event) =~ ~s|data-main-action="send_update"|
    assert {:ok, 2} = Events.send_updates(event, :system)
    refute page(conn, project, event) =~ ~s|data-main-action="send_update"|
  end

  test "the main action follows the state of the event" do
    now = ~U[2027-01-10 12:00:00Z]
    later = ~U[2027-01-20 18:00:00Z]
    earlier = ~U[2027-01-05 18:00:00Z]
    sent = ~U[2027-01-01 10:00:00Z]

    event = %Events.Event{state: :draft, starts_at: later}
    assert EventView.main_action(event, false, now) == :send_invitations

    event = %{event | state: :published, invitations_sent_at: sent}
    assert EventView.main_action(event, false, now) == :remind
    assert EventView.main_action(event, true, now) == :send_update
    assert EventView.main_action(%{event | starts_at: earlier}, false, now) == :attendance
    assert EventView.main_action(%{event | state: :cancelled}, false, now) == nil
  end
end
