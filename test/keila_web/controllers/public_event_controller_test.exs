defmodule KeilaWeb.PublicEventControllerTest do
  use KeilaWeb.ConnCase, async: true

  import Keila.EventsTestHelper
  alias Keila.Events

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    {event, [p]} = published_event!(project)
    %{event: event, participant: p, project: project}
  end

  defp link_path(p) do
    hmac = Events.reply_link_hmac(p.id, p.link_version)
    "/e/#{p.id}/#{p.link_version}/#{hmac}"
  end

  test "opening the link does not change the reply and redirects without the HMAC", %{
    conn: conn,
    event: event,
    participant: p
  } do
    conn = get(conn, link_path(p))
    assert redirected_to(conn) == "/e/r/#{event.id}"
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert get_resp_header(conn, "referrer-policy") == ["no-referrer"]
    assert Events.get_participant(p.id).state == :pending

    conn = get(recycle(conn), "/e/r/#{event.id}")
    body = html_response(conn, 200)
    assert body =~ "Monthly meeting"
    assert body =~ "I will attend"
  end

  test "replying through the page", %{conn: conn, event: event, participant: p} do
    conn = get(conn, link_path(p))
    conn = post(recycle(conn), "/e/r/#{event.id}", %{"reply" => "accept"})
    assert html_response(conn, 200) =~ "Your reply has been saved."
    assert Events.get_participant(p.id).state == :accepted

    conn = post(recycle(conn), "/e/r/#{event.id}", %{"reply" => "decline"})
    assert html_response(conn, 200)
    assert Events.get_participant(p.id).state == :declined
  end

  test "invalid and revoked links are rejected", %{conn: conn, event: event, participant: p} do
    assert html_response(get(conn, "/e/#{p.id}/1/invalid"), 404) =~ "Link not valid"

    path = link_path(p)
    {:ok, _} = Events.revoke_reply_link(p, {:user, 1})
    assert html_response(get(conn, path), 404)

    # Session from before the revocation is no longer accepted
    conn = get(build_conn(), link_path(Events.get_participant(p.id)))
    {:ok, _} = Events.revoke_reply_link(Events.get_participant(p.id), {:user, 1})
    assert html_response(get(recycle(conn), "/e/r/#{event.id}"), 404)
  end

  test "the reply page needs a session for this event", %{conn: conn, event: event} do
    assert html_response(get(conn, "/e/r/#{event.id}"), 404)
    assert html_response(post(conn, "/e/r/#{event.id}", %{"reply" => "accept"}), 404)
  end

  test "calendar file", %{conn: conn, event: event, participant: p} do
    conn = get(conn, link_path(p))
    conn = get(recycle(conn), "/e/r/#{event.id}/calendar.ics")
    assert [ct] = get_resp_header(conn, "content-type")
    assert ct =~ "text/calendar"
    body = response(conn, 200)
    assert body =~ "BEGIN:VEVENT"
    assert body =~ "UID:#{event.id}@"
    assert body =~ "SEQUENCE:1"
    refute body =~ "ATTENDEE"
  end

  test "shows entry code and files in the event language and serves the files", %{
    conn: conn,
    event: event,
    participant: p
  } do
    {:ok, event} =
      Events.update_event(event, %{"language" => "lb", "access_code" => "8813"}, {:user, 1})

    path = Path.join(System.tmp_dir!(), "public-event-#{System.unique_integer([:positive])}")
    File.write!(path, "%PDF-1.4 test")
    on_exit(fn -> File.rm(path) end)

    {:ok, attachment} =
      Events.add_attachment(event, %{path: path, filename: "Dagesuerdnung.pdf"}, {:user, 1})

    conn = get(conn, link_path(p))
    body = html_response(get(recycle(conn), "/e/r/#{event.id}"), 200)
    assert body =~ "Code fir eran: 8813"
    assert body =~ "Ech kommen"
    assert body =~ "Dagesuerdnung.pdf"

    conn = get(recycle(conn), "/e/r/#{event.id}/files/#{attachment.id}")
    assert response(conn, 200) == "%PDF-1.4 test"
    assert ["application/pdf"] = get_resp_header(conn, "content-type")
    assert [disposition] = get_resp_header(conn, "content-disposition")
    assert disposition =~ "attachment;"

    # Without the session from the personal link, files are not available
    assert html_response(get(build_conn(), "/e/r/#{event.id}/files/#{attachment.id}"), 404)
  end

  test "the entry code is no longer shown once the event has ended", %{
    conn: conn,
    event: event,
    participant: p
  } do
    {:ok, event} = Events.update_event(event, %{"access_code" => "8813"}, {:user, 1})
    yesterday = DateTime.utc_now() |> DateTime.add(-2, :day) |> DateTime.truncate(:second)

    event
    |> Ecto.Changeset.change(starts_at: yesterday, ends_at: DateTime.add(yesterday, 3600))
    |> Keila.Repo.update!()

    conn = get(conn, link_path(p))
    body = html_response(get(recycle(conn), "/e/r/#{event.id}"), 200)
    assert body =~ "Monthly meeting"
    refute body =~ "8813"
  end

  test "removed participants see neither code nor files", %{
    conn: conn,
    event: event,
    participant: p
  } do
    {:ok, event} = Events.update_event(event, %{"access_code" => "8813"}, {:user, 1})
    conn = get(conn, link_path(p))
    {:ok, _} = Events.remove_participant(p, {:user, 1})

    body = html_response(get(recycle(conn), "/e/r/#{event.id}"), 200)
    refute body =~ "8813"
  end

  test "opening a link is limited per participant, not per IP address", %{
    conn: conn,
    participant: p,
    event: event,
    project: project
  } do
    path = link_path(p)

    for _ <- 1..30, do: assert(redirected_to(get(build_conn(), path)) == "/e/r/#{event.id}")
    assert html_response(get(build_conn(), path), 429)

    # Another participant behind the same proxy address is not affected
    {other_event, [other]} = published_event!(project)
    assert redirected_to(get(conn, link_path(other))) == "/e/r/#{other_event.id}"
  end

  test "replies are limited per participant from the session", %{
    conn: conn,
    event: event,
    participant: p
  } do
    conn = get(conn, link_path(p))

    conn =
      Enum.reduce(1..30, conn, fn _, conn ->
        conn = post(recycle(conn), "/e/r/#{event.id}", %{"reply" => "accept"})
        assert html_response(conn, 200)
        conn
      end)

    assert html_response(post(recycle(conn), "/e/r/#{event.id}", %{"reply" => "accept"}), 429)
  end
end
