defmodule KeilaWeb.PollAnonymousCountsTest do
  @moduledoc """
  The pages of an anonymous poll show no numbers while it runs, and none at all
  with fewer than three answers.
  """
  use KeilaWeb.ConnCase

  alias Keila.Polls
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    %{conn: conn, project: project}
  end

  defp at(days) do
    DateTime.utc_now()
    |> DateTime.add(days * 86_400, :second)
    |> DateTime.truncate(:second)
  end

  defp open_with!(project, n, attrs \\ %{}) do
    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Next board meeting",
            "time_zone" => "Europe/Luxembourg",
            "anonymous" => true,
            "options" => [%{"starts_at" => at(10)}, %{"starts_at" => at(11)}]
          },
          attrs
        )
      )

    contacts = insert_n!(:contact, n, fn _ -> [project_id: project.id] end)
    {:ok, ^n} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    {poll, Polls.get_poll_participants(poll)}
  end

  defp answer_dates!(poll, participants) do
    [a, b] = Enum.map(poll.options, &to_string(&1.id))
    Enum.each(participants, &({:ok, _} = Polls.answer(&1, %{a => "yes", b => "no"})))
  end

  defp organiser_page(conn, project, poll),
    do: conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)

  # The answer page as the invited person sees it
  defp answer_page(participant, poll) do
    hmac = Polls.answer_link_hmac(participant.id, participant.link_version)
    conn = build_conn() |> get("/p/#{participant.id}/#{participant.link_version}/#{hmac}")
    conn |> recycle() |> get("/p/r/#{poll.id}") |> html_response(200)
  end

  test "running: no numbers, no best date, no way to choose a date", %{
    conn: conn,
    project: project
  } do
    {poll, [first | _] = participants} = open_with!(project, 3)
    answer_dates!(poll, participants)

    body = organiser_page(conn, project, poll)
    assert body =~ "You will see the result once the poll is closed"
    refute body =~ "✓ 3 ·"
    refute body =~ "best date"
    refute body =~ "poll-recommendation"
    refute body =~ "By agreement"
    refute body =~ "poll-fix-link"
    refute body =~ "Fewer than 3 answers"

    index = conn |> get(Routes.poll_path(conn, :index, project.id)) |> html_response(200)
    refute index =~ "poll-card-date"

    page = answer_page(first, poll)
    assert page =~ "The result appears only after the poll is closed"
    refute page =~ "If need be: 0"
    refute page =~ "Best date so far"
  end

  test "closed with three answers: numbers for everybody", %{conn: conn, project: project} do
    {poll, [first | _] = participants} = open_with!(project, 3)
    answer_dates!(poll, participants)
    {:ok, _} = Polls.close_poll(poll)

    body = organiser_page(conn, project, poll)
    assert body =~ "✓ 3 ·"
    assert body =~ "best date"
    assert body =~ "Most yes: 3. The next best date has 0."
    assert body =~ "poll-fix-link"
    refute body =~ "poll-result-hidden"

    page = answer_page(first, poll)
    assert page =~ "Yes: 3"
    refute page =~ "poll-result-hidden"
  end

  test "closed with two answers: no numbers, the date can still be fixed", %{
    conn: conn,
    project: project
  } do
    {poll, [p1, p2, _]} = open_with!(project, 3)
    answer_dates!(poll, [p1, p2])
    {:ok, _} = Polls.close_poll(poll)
    [option | _] = poll.options

    body = organiser_page(conn, project, poll)
    assert body =~ "Fewer than 3 answers"
    refute body =~ "✓ 2 ·"
    assert body =~ "poll-fix-link"

    fix =
      conn
      |> get(Routes.poll_path(conn, :fix, project.id, poll.id, option_id: option.id))
      |> html_response(200)

    assert fix =~ "Fewer than 3 answers"
    assert fix =~ "Have not answered"
    refute fix =~ "Can come"

    page = answer_page(p1, poll)
    assert page =~ "Fewer than 3 answers"
    refute page =~ "Yes: 2"
  end

  test "closed: a date only one person answered shows no numbers", %{
    conn: conn,
    project: project
  } do
    {poll, [p1, _, p3] = participants} = open_with!(project, 3)
    answer_dates!(poll, participants)

    {:ok, _} =
      Polls.update_poll(poll, %{
        "options" =>
          Enum.map(poll.options, &%{"id" => &1.id, "starts_at" => &1.starts_at}) ++
            [%{"starts_at" => at(12)}]
      })

    poll = Polls.get_poll(poll.id)
    [a, b, added] = Enum.map(poll.options, &to_string(&1.id))
    {:ok, _} = Polls.answer(p3, %{a => "yes", b => "no", added => "maybe"})
    {:ok, _} = Polls.close_poll(poll)

    body = organiser_page(conn, project, poll)
    assert body =~ "✓ 3 ·"
    assert body =~ "poll-result-hidden"
    refute body =~ "~ 1"

    fix =
      conn
      |> get(Routes.poll_path(conn, :fix, project.id, poll.id, option_id: added))
      |> html_response(200)

    assert fix =~ "Fewer than 3 answers"
    refute fix =~ "Can come"

    page = answer_page(p1, poll)
    assert page =~ "Yes: 3"
    assert page =~ "Fewer than 3 answers"
    refute page =~ "If need be: 1"
  end

  test "closed: the only date with numbers is not called the best one", %{
    conn: conn,
    project: project
  } do
    {poll, [p1 | _] = participants} = open_with!(project, 3)
    [a, b] = Enum.map(poll.options, &to_string(&1.id))
    Enum.each(participants, &({:ok, _} = Polls.answer(&1, %{a => "yes"})))
    {:ok, _} = Polls.close_poll(poll)
    poll = Polls.get_poll(poll.id)
    assert Map.keys(Polls.totals(poll)) == [a]
    refute Map.has_key?(Polls.totals(poll), b)

    body = organiser_page(conn, project, poll)
    assert body =~ "✓ 3 ·"
    refute body =~ "best date"
    refute body =~ "Highlighted:"
    refute body =~ "poll-recommendation"
    refute body =~ "bg-green-900"
    form = body |> Floki.parse_document!() |> Floki.find("#poll-close-option")
    assert Floki.find(form, "option[selected]") == []

    index = conn |> get(Routes.poll_path(conn, :index, project.id)) |> html_response(200)
    refute index =~ "Best date so far"

    page = answer_page(p1, poll)
    assert page =~ "Yes: 3"
    refute page =~ "Best date so far"
  end

  test "a limit from an earlier version is explained on both pages", %{
    conn: conn,
    project: project
  } do
    {poll, [p1, p2]} =
      open_with!(project, 2, %{
        "kind" => "choice",
        "anonymous" => false,
        "max_choices" => 1,
        "options" => [%{"label" => "Red", "capacity" => 1}, %{"label" => "Blue"}]
      })

    poll = poll |> Ecto.Changeset.change(anonymous: true) |> Keila.Repo.update!()
    [red, _blue] = poll.options
    {:ok, _} = Polls.answer_all(p1, %{to_string(red.id) => "yes"})

    page = answer_page(p2, poll)
    assert page =~ "Full"
    assert page =~ "can reveal what a person chose"
    refute page =~ "place left"

    body = organiser_page(conn, project, poll)
    refute body =~ "1<span"

    form = conn |> get(Routes.poll_path(conn, :edit, project.id, poll.id)) |> html_response(200)
    assert form =~ "can reveal what a person chose"
  end

  test "the form says why an anonymous poll takes no limit", %{conn: conn, project: project} do
    params = %{
      "title" => "Workshops",
      "kind" => "choice",
      "time_zone" => "Europe/Luxembourg",
      "anonymous" => "true",
      "options" => %{"0" => %{"label" => "Red", "capacity" => "5"}}
    }

    body =
      conn
      |> post(Routes.poll_path(conn, :create, project.id), poll: params)
      |> html_response(200)

    assert body =~ "An anonymous poll cannot limit the places"
  end
end
