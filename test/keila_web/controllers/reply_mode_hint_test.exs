defmodule KeilaWeb.ReplyModeHintTest do
  use KeilaWeb.ConnCase
  @moduletag :events

  alias Keila.Events
  alias Keila.Repo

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

    %{conn: conn, project: project, event: event}
  end

  defp add_people(event, number) do
    ids =
      for _ <- 1..number,
          do: insert!(:contact, project_id: event.project_id, email: unique_email()).id

    {:ok, ^number} = Events.add_participants(event, ids, nil)
    Events.get_event_participants(event)
  end

  defp unique_email, do: "person#{System.unique_integer([:positive])}@example.org"

  defp page(conn, path), do: conn |> get(path) |> html_response(200) |> Floki.parse_document!()

  defp modes(html),
    do: html |> Floki.find("#reply-mode-hint p") |> Floki.attribute("data-reply-mode")

  defp text(html), do: html |> Floki.find("#reply-mode-hint") |> Floki.text(sep: " ")

  test "a new event explains every mode next to the field, without a number", %{
    conn: conn,
    project: project
  } do
    html = page(conn, Routes.event_path(conn, :new, project.id))

    assert modes(html) == ["opt_in", "opt_out", "explicit", "info"]
    assert text(html) =~ "Only people who accept count."
    assert text(html) =~ "Everyone is planned. People who cannot come decline."
    refute text(html) =~ "currently"

    assert Floki.attribute(html, "select[name='event[reply_mode]']", "aria-describedby") ==
             ["reply-mode-hint"]

    assert Floki.find(html, ".reply-mode-choice #reply-mode-hint") != []
  end

  test "the number counts the people who would be planned", %{
    conn: conn,
    project: project,
    event: event
  } do
    path = Routes.event_path(conn, :edit, project.id, event.id)
    refute text(page(conn, path)) =~ "currently"

    [first | _] = add_people(event, 3)
    first |> Ecto.Changeset.change(state: :declined) |> Repo.update!()

    assert text(page(conn, path)) =~ "Everyone is planned, currently 2 people."
  end

  test "once invitations are out only the chosen mode is explained", %{
    conn: conn,
    project: project,
    event: event
  } do
    add_people(event, 1)

    event
    |> Ecto.Changeset.change(invitations_sent_at: DateTime.utc_now(:second))
    |> Repo.update!()

    html = page(conn, Routes.event_path(conn, :edit, project.id, event.id))

    assert modes(html) == ["opt_in"]
    assert Floki.find(html, ".reply-mode-name") == []
    # The stylesheet hides texts inside this element until a mode is selected.
    assert Floki.find(html, ".reply-mode-choice") == []
  end

  test "the check before sending says what the mode means", %{
    conn: conn,
    project: project,
    event: event
  } do
    add_people(event, 1)

    html =
      page(conn, Routes.event_send_path(conn, :new, project.id, event.id, kind: "invitation"))

    assert modes(html) == ["opt_in"]
    assert text(html) =~ "Opt-in"
    assert text(html) =~ "Only people who accept count."
  end

  test "the check links to what is missing", %{conn: conn, project: project, event: event} do
    event |> Ecto.Changeset.change(sender_id: nil) |> Repo.update!()

    html =
      page(conn, Routes.event_send_path(conn, :new, project.id, event.id, kind: "invitation"))

    assert Floki.attribute(html, "li[data-check='sender'] a", "href") ==
             [Routes.event_path(conn, :edit, project.id, event.id)]

    assert Floki.attribute(html, "li[data-check='recipients'] a", "href") ==
             [Routes.event_path(conn, :show, project.id, event.id, tab: :participants)]

    review =
      page(conn, Routes.event_assistant_path(conn, :show, project.id, event.id, "review"))

    assert Routes.event_assistant_path(conn, :show, project.id, event.id, "invitation") in Floki.attribute(
             review,
             "dd a",
             "href"
           )
  end

  test "types, templates and the assistant explain the modes too", %{
    conn: conn,
    project: project,
    event: event
  } do
    for path <- [
          Routes.event_type_path(conn, :new, project.id),
          Routes.event_template_path(conn, :new, project.id),
          Routes.event_assistant_path(conn, :show, project.id, event.id, "replies")
        ] do
      assert modes(page(conn, path)) == ["opt_in", "opt_out", "explicit", "info"], path
    end
  end
end
