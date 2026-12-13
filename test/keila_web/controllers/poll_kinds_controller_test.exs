defmodule KeilaWeb.PollKindsControllerTest do
  use KeilaWeb.ConnCase

  alias Keila.Polls

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    contact = insert!(:contact, project_id: project.id)

    %{conn: conn, project: project, contact: contact}
  end

  defp create(conn, project, params) do
    params = Map.merge(%{"title" => "Summer party", "time_zone" => "Europe/Luxembourg"}, params)
    conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})
    [_, id] = Regex.run(~r{/polls/([^/]+)}, redirected_to(conn))

    Polls.get_poll(id)
  end

  defp answer_page(poll, contact) do
    {:ok, _} = Polls.add_participants(poll, [contact.id])
    [participant] = Polls.get_poll_participants(poll)
    path = participant |> Polls.answer_url() |> URI.parse() |> Map.fetch!(:path)

    build_conn() |> get(path) |> recycle()
  end

  test "the new form offers the four kinds", %{conn: conn, project: project} do
    html =
      conn |> get(Routes.poll_path(conn, :new, project.id, kind: :choice)) |> html_response(200)

    for label <- ["Find a date", "Vote", "Choice", "Helper list"], do: assert(html =~ label)
    assert html =~ "data-poll-choices"
  end

  test "a choice is created, answered and shown", context do
    %{conn: conn, project: project, contact: contact} = context

    poll =
      create(conn, project, %{
        "kind" => "choice",
        "options" => %{
          "0" => %{"label" => "Cake", "capacity" => "2"},
          "1" => %{"label" => "Coffee", "capacity" => ""},
          "2" => %{"label" => "", "capacity" => ""}
        }
      })

    assert Enum.map(poll.options, & &1.label) == ["Cake", "Coffee"]
    {:ok, poll} = Polls.open_poll(poll)
    page = answer_page(poll, contact)
    path = Routes.public_poll_path(page, :show, poll.id)
    html = page |> get(path) |> html_response(200)

    assert html =~ "Cake"
    assert html =~ "2 places left"

    [_, token] = Regex.run(~r{name="form" value="([^"]+)"}, html)
    cake = poll.options |> hd() |> Map.fetch!(:id) |> to_string()

    saved =
      page
      |> get(path)
      |> recycle()
      |> post(Routes.public_poll_path(page, :answer, poll.id), %{
        "form" => token,
        "choices" => [cake]
      })
      |> html_response(200)

    assert saved =~ "Your answers have been saved."
    assert saved =~ "1 place left"

    show = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)

    assert show =~ ~s(id="poll-bars")
    refute show =~ "Choose this date"
  end

  test "a vote says that it is an opinion", %{conn: conn, project: project, contact: contact} do
    poll = create(conn, project, %{"kind" => "vote"})
    {:ok, poll} = Polls.open_poll(poll)
    page = answer_page(poll, contact)
    html = page |> get(Routes.public_poll_path(page, :show, poll.id)) |> html_response(200)

    assert html =~ "Abstain"
    assert html =~ "only if your statutes allow online votes"
  end
end
