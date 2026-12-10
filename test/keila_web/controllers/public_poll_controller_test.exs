defmodule KeilaWeb.PublicPollControllerTest do
  use KeilaWeb.ConnCase, async: true

  alias Keila.Polls

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))

    starts_at =
      DateTime.utc_now() |> DateTime.add(7 * 86_400, :second) |> DateTime.truncate(:second)

    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Summer party",
        "time_zone" => "Europe/Luxembourg",
        "options" => [
          %{"starts_at" => starts_at},
          %{"starts_at" => DateTime.add(starts_at, 86_400, :second)}
        ]
      })

    contacts =
      for name <- ["Anna", "Ben"],
          do: insert!(:contact, project_id: project.id, first_name: name, last_name: "Test")

    {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    [p1, p2] = Polls.get_poll_participants(poll)
    %{poll: poll, p1: p1, p2: p2}
  end

  defp link_path(p),
    do: "/p/#{p.id}/#{p.link_version}/#{Polls.answer_link_hmac(p.id, p.link_version)}"

  defp option_ids(poll), do: Enum.map(poll.options, &to_string(&1.id))

  test "opening the link only shows the form", %{conn: conn, poll: poll, p1: p} do
    conn = get(conn, link_path(p))
    assert redirected_to(conn) == "/p/r/#{poll.id}"
    assert get_resp_header(conn, "cache-control") == ["no-store"]
    assert get_resp_header(conn, "referrer-policy") == ["no-referrer"]

    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
    assert body =~ "Summer party"
    assert body =~ "Save answers"
    refute body =~ "Yes: 0"
    assert is_nil(Polls.get_participant(p.id).answered_at)
  end

  test "answering shows totals but no names", %{conn: conn, poll: poll, p1: p1, p2: p2} do
    [a, b] = option_ids(poll)
    {:ok, _} = Polls.answer(p2, %{a => "yes"})

    conn = get(conn, link_path(p1))
    conn = post(recycle(conn), "/p/r/#{poll.id}", %{"answers" => %{a => "yes", b => "no"}})
    body = html_response(conn, 200)
    assert body =~ "Your answers have been saved."
    assert body =~ "Yes: 2"
    refute body =~ "Ben"
    assert Polls.answers_of(p1) == %{a => :yes, b => :no}
  end

  test "names are shown when the poll shows names", %{conn: conn, poll: poll, p1: p1, p2: p2} do
    [a, _] = option_ids(poll)
    {:ok, poll} = Polls.update_poll(poll, %{"show_names" => true})
    {:ok, _} = Polls.answer(p2, %{a => "yes"})

    conn = get(conn, link_path(p1))
    conn = post(recycle(conn), "/p/r/#{poll.id}", %{"answers" => %{a => "maybe"}})
    body = html_response(conn, 200)
    assert body =~ "Ben Test"
    assert body =~ "Anna Test"
  end

  test "invalid answers and closed polls", %{conn: conn, poll: poll, p1: p} do
    [a, _] = option_ids(poll)
    conn = get(conn, link_path(p))

    conn2 = post(recycle(conn), "/p/r/#{poll.id}", %{"answers" => %{a => "perhaps"}})
    assert html_response(conn2, 422) =~ "could not be saved"

    {:ok, _} = Polls.close_poll(poll, a)
    conn3 = post(recycle(conn), "/p/r/#{poll.id}", %{"answers" => %{a => "yes"}})
    body = html_response(conn3, 422)
    assert body =~ "no longer accepts answers"
    assert body =~ "The date has been fixed"
    assert Polls.answers_of(p) == %{}
  end

  test "invalid, revoked and foreign links", %{conn: conn, poll: poll, p1: p} do
    assert html_response(get(conn, "/p/#{p.id}/1/invalid"), 404) =~ "Link not valid"
    assert html_response(get(conn, "/p/r/#{poll.id}"), 404)
    assert html_response(post(conn, "/p/r/#{poll.id}", %{"answers" => %{}}), 404)

    # An event reply link with the same id is not a poll link
    event_hmac = Keila.Events.reply_link_hmac(p.id, 1)
    assert html_response(get(conn, "/p/#{p.id}/1/#{event_hmac}"), 404)

    conn = get(build_conn(), link_path(p))
    {:ok, _} = Polls.revoke_answer_link(p)
    assert html_response(get(recycle(conn), "/p/r/#{poll.id}"), 404)
  end

  test "draft polls are not shown", %{conn: conn, poll: poll} do
    {:ok, draft} =
      Polls.create_poll(poll.project_id, %{
        "title" => "Draft",
        "options" => [%{"starts_at" => DateTime.utc_now() |> DateTime.truncate(:second)}]
      })

    contact = insert!(:contact, project_id: poll.project_id)
    {:ok, 1} = Polls.add_participants(draft, [contact.id])
    [p] = Polls.get_poll_participants(draft)

    conn = get(conn, link_path(p))
    assert html_response(get(recycle(conn), "/p/r/#{draft.id}"), 404)
  end

  test "the page uses the language of the poll", %{conn: conn, poll: poll, p1: p} do
    {:ok, poll} = Polls.update_poll(poll, %{"language" => "de"})
    conn = get(conn, link_path(p))
    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
    assert body =~ "Antworten speichern"
    assert body =~ "Wenn nötig"
  end
end
