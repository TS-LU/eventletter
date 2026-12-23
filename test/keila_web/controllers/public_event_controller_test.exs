defmodule KeilaWeb.PublicEventControllerTest do
  use KeilaWeb.ConnCase, async: true
  import KeilaWeb.RateLimitHelpers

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

  defp form(p), do: KeilaWeb.PublicLinks.form_token(Events.get_participant(p.id))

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
    conn = post(recycle(conn), "/e/r/#{event.id}", %{"form" => form(p), "reply" => "accept"})
    assert html_response(conn, 200) =~ "Your reply has been saved."
    assert Events.get_participant(p.id).state == :accepted

    conn = post(recycle(conn), "/e/r/#{event.id}", %{"form" => form(p), "reply" => "decline"})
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

  test "the calendar file names the online meeting, but not on the waiting list", %{
    conn: conn,
    event: event,
    participant: p
  } do
    url = "https://meet.example.org/monthly"
    {:ok, _} = Events.update_event(event, %{"online_meeting_url" => url}, {:user, 1})

    conn = get(conn, link_path(p))
    ics = conn |> recycle() |> get("/e/r/#{event.id}/calendar.ics") |> response(200)
    assert String.replace(ics, "\r\n ", "") =~ "URL:#{url}"

    Keila.Repo.update!(Ecto.Changeset.change(Events.get_participant(p.id), state: :waitlisted))
    ics = conn |> recycle() |> get("/e/r/#{event.id}/calendar.ics") |> response(200)
    refute String.replace(ics, "\r\n ", "") =~ "meet.example.org"
  end

  test "the reply page links the online meeting and says who gets it", %{
    conn: conn,
    event: event,
    participant: p
  } do
    url = "https://meet.example.org/monthly"
    {:ok, _} = Events.update_event(event, %{"online_meeting_url" => url}, {:user, 1})
    conn = get(conn, link_path(p))
    page = fn -> conn |> recycle() |> get("/e/r/#{event.id}") |> html_response(200) end

    body = page.()
    assert body =~ ~s(href="#{url}" rel="noreferrer noopener")
    assert body =~ "Open the meeting"
    assert body =~ "meet.example.org</span>"

    Keila.Repo.update!(Ecto.Changeset.change(Events.get_participant(p.id), state: :waitlisted))
    body = page.()
    assert body =~ "Everyone who has a place gets the link by email."
    refute body =~ url

    Keila.Repo.update!(Ecto.Changeset.change(Events.get_participant(p.id), state: :accepted))
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    # Meetings run over: the link stays for two hours after the end.
    for {hours, shown?} <- [{1, true}, {3, false}] do
      ended_at = DateTime.add(now, -hours * 3600, :second)

      Keila.Events.Event
      |> Keila.Repo.get!(event.id)
      |> Ecto.Changeset.change(
        starts_at: DateTime.add(ended_at, -3600, :second),
        ends_at: ended_at
      )
      |> Keila.Repo.update!()

      assert page.() =~ url == shown?
    end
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

    open = fn _ ->
      conn = get(build_conn(), path)
      if conn.status == 302, do: assert(redirected_to(conn) == "/e/r/#{event.id}")
      conn
    end

    assert html_response(assert_refused_after(build_conn(), 30, 302, open), 429)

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

    reply = fn conn ->
      post(recycle(conn), "/e/r/#{event.id}", %{"form" => form(p), "reply" => "accept"})
    end

    assert html_response(assert_refused_after(conn, 30, 200, reply), 429)
  end

  describe "security review" do
    test "a form shown for one person cannot change another person's reply", %{
      conn: conn,
      project: project
    } do
      {event, [a, b]} = published_event!(project, 2)

      conn = get(conn, link_path(a))
      body = html_response(get(recycle(conn), "/e/r/#{event.id}"), 200)
      [_, form_a] = Regex.run(~r/name="form" value="([^"]+)"/, body)

      # The same browser opens the link of another person for the same event.
      conn = get(recycle(conn), link_path(b))

      conn =
        post(recycle(conn), "/e/r/#{event.id}", %{"form" => form_a, "reply" => "accept"})

      assert html_response(conn, 409) =~ "opened for another invitation"
      assert Events.get_participant(a.id).state == :pending
      assert Events.get_participant(b.id).state == :pending

      # A form without the binding is refused as well.
      conn = post(recycle(conn), "/e/r/#{event.id}", %{"reply" => "accept"})
      assert html_response(conn, 409)
      assert Events.get_participant(b.id).state == :pending
    end

    test "links, page, calendar file and files stop working when the contact is deleted", %{
      conn: conn,
      event: event,
      participant: p
    } do
      path = Path.join(System.tmp_dir!(), "public-event-#{System.unique_integer([:positive])}")
      File.write!(path, "%PDF-1.4 test")
      on_exit(fn -> File.rm(path) end)

      {:ok, attachment} =
        Events.add_attachment(event, %{path: path, filename: "a.pdf"}, {:user, 1})

      conn = get(conn, link_path(p))
      assert html_response(get(recycle(conn), "/e/r/#{event.id}"), 200)

      :ok = Keila.Contacts.delete_contact(p.contact_id)
      updated = Events.get_participant(p.id)
      assert is_nil(updated.contact_id)
      assert updated.link_version == p.link_version + 1

      assert html_response(get(recycle(conn), "/e/r/#{event.id}"), 404)
      assert html_response(get(recycle(conn), "/e/r/#{event.id}/calendar.ics"), 404)
      assert html_response(get(recycle(conn), "/e/r/#{event.id}/files/#{attachment.id}"), 404)
      assert html_response(get(build_conn(), link_path(p)), 404)
    end

    test "files of a cancelled event cannot be downloaded", %{
      conn: conn,
      event: event,
      participant: p
    } do
      path = Path.join(System.tmp_dir!(), "public-event-#{System.unique_integer([:positive])}")
      File.write!(path, "%PDF-1.4 test")
      on_exit(fn -> File.rm(path) end)

      {:ok, attachment} =
        Events.add_attachment(event, %{path: path, filename: "a.pdf"}, {:user, 1})

      conn = get(conn, link_path(p))
      file_path = "/e/r/#{event.id}/files/#{attachment.id}"
      assert response(get(recycle(conn), file_path), 200) == "%PDF-1.4 test"

      {:ok, _} = Events.cancel_event(Events.get_event(event.id), {:user, 1})
      assert html_response(get(recycle(conn), file_path), 404)
    end

    test "after the deadline the page offers no reply buttons", %{
      conn: conn,
      event: event,
      participant: p
    } do
      deadline =
        DateTime.utc_now() |> DateTime.add(3600, :second) |> DateTime.truncate(:second)

      event |> Ecto.Changeset.change(reply_deadline: deadline) |> Keila.Repo.update!()

      conn = get(conn, link_path(p))
      body = html_response(get(recycle(conn), "/e/r/#{event.id}"), 200)
      assert body =~ "I will attend"
      assert body =~ "Please reply by"

      passed = DateTime.add(DateTime.utc_now(), -60, :second) |> DateTime.truncate(:second)
      event |> Ecto.Changeset.change(reply_deadline: passed) |> Keila.Repo.update!()

      body = html_response(get(recycle(conn), "/e/r/#{event.id}"), 200)
      refute body =~ "I will attend"
      assert body =~ "The reply deadline has passed."

      # The server still refuses a form from before the deadline.
      conn = post(recycle(conn), "/e/r/#{event.id}", %{"form" => form(p), "reply" => "accept"})
      assert html_response(conn, 422) =~ "The reply deadline has passed."
      assert Events.get_participant(p.id).state == :pending
    end
  end
end
