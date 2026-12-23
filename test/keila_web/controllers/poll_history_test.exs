defmodule KeilaWeb.PollHistoryTest do
  use KeilaWeb.ConnCase

  alias Keila.{Polls, Repo, Roles}
  alias Keila.Polls.{History, HistoryEntry, Open}
  import Keila.OpenPollsTestHelper
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {user, _} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    sender = insert!(:mailings_sender, project_id: project.id)
    %{conn: conn, project: project, sender: sender, user: user}
  end

  defp create_poll(conn, project, extra \\ %{}) do
    params =
      Map.merge(
        %{
          "title" => "Next board meeting",
          "time_zone" => "Europe/Luxembourg",
          "closes_at_local" => "2099-02-20T12:00",
          "options" => %{
            "0" => %{"date" => "2099-03-02", "start" => "19:30", "end" => "21:00"},
            "1" => %{"date" => "2099-03-03", "start" => "", "end" => ""}
          }
        },
        extra
      )

    conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})
    path = redirected_to(conn)
    Polls.get_project_poll(project.id, path |> String.split("/") |> List.last())
  end

  # The fields of the edit form as they are filled in
  defp form_params(poll) do
    options =
      for {option, index} <- Enum.with_index(poll.options), into: %{} do
        local = DateTime.shift_zone!(option.starts_at, poll.time_zone)

        row =
          if option.all_day do
            %{"date" => Date.to_iso8601(local), "start" => "", "end" => ""}
          else
            ends = DateTime.shift_zone!(option.ends_at, poll.time_zone)

            %{
              "date" => Date.to_iso8601(local),
              "start" => Calendar.strftime(local, "%H:%M"),
              "end" => Calendar.strftime(ends, "%H:%M")
            }
          end

        {to_string(index), Map.put(row, "id", to_string(option.id))}
      end

    %{
      "title" => poll.title,
      "time_zone" => poll.time_zone,
      "closes_at_local" => "2099-02-20T12:00",
      "options" => options
    }
  end

  defp actions(poll), do: poll |> History.list() |> elem(0) |> Enum.map(& &1.action)

  defp show(conn, project, poll),
    do: conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)

  test "records what organisers do with a poll", %{conn: conn, project: project, user: user} do
    poll = create_poll(conn, project)
    update = Routes.poll_path(conn, :update, project.id, poll.id)

    put(conn, update, %{"poll" => form_params(poll)})
    assert actions(poll) == ["created"]

    put(conn, update, %{"poll" => Map.put(form_params(poll), "title", "Annual meeting")})
    post(conn, Routes.poll_path(conn, :open, project.id, poll.id))
    post(conn, Routes.poll_path(conn, :close, project.id, poll.id))
    post(conn, Routes.poll_path(conn, :archive, project.id, poll.id))

    assert actions(poll) == ["archived", "closed", "opened", "edited", "created"]

    html = show(conn, project, poll)
    assert html =~ "Change history"
    assert html =~ "Poll created"
    assert html =~ "Changed: Title"
    assert html =~ user.email
    assert html =~ "Entries are deleted after 12 months."
    refute html =~ "Changes are recorded since"
  end

  test "records invitations with their number and reminders without",
       %{conn: conn, project: project, sender: sender} do
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    poll = create_poll(conn, project, %{"sender_id" => sender.id})

    post(conn, Routes.poll_path(conn, :add_participants, project.id, poll.id), %{
      "contact_ids" => Enum.map(contacts, &to_string(&1.id))
    })

    post(conn, Routes.poll_path(conn, :open, project.id, poll.id))
    post(conn, Routes.poll_path(conn, :send_invitations, project.id, poll.id))
    post(conn, Routes.poll_path(conn, :remind_now, project.id, poll.id))

    entries = poll |> History.list() |> elem(0) |> Map.new(&{&1.action, &1.details})

    assert entries["invitees_added"] == %{"count" => 2}
    assert entries["invitations_sent"] == %{"count" => 2}
    assert entries["reminder_sent"] == %{}

    assert show(conn, project, poll) =~ "Invitation sent to 2 people"
  end

  test "records nothing about answers, also those entered by organisers",
       %{conn: conn, project: project} do
    contact = insert!(:contact, project_id: project.id)

    for anonymous <- [false, true] do
      poll = create_poll(conn, project, %{"anonymous" => to_string(anonymous)})
      {:ok, 1} = Polls.add_participants(poll, [contact.id])
      post(conn, Routes.poll_path(conn, :open, project.id, poll.id))
      before = actions(poll)

      [participant] = Polls.get_poll_participants(poll)
      answers = Map.new(poll.options, &{to_string(&1.id), "yes"})

      if anonymous do
        :ok = elem(Polls.answer_all(participant, answers), 0)
      else
        path = Routes.poll_path(conn, :save_answers, project.id, poll.id, participant.id)
        shown = Jason.encode!(Polls.shown_options(Polls.get_poll(poll.id)))
        post(conn, path, %{"answers" => answers, "shown" => shown})
        assert Repo.reload!(participant).answered_at
      end

      assert actions(poll) == before
    end
  end

  test "names are only shown to members who may edit",
       %{conn: conn, project: project, user: user} do
    poll = create_poll(conn, project)
    other = insert!(:activated_user)
    :ok = Roles.add_member(project, other.email, :responsible)
    :ok = Roles.set_role(project, user.id, :helper)

    html = show(conn, project, poll)
    history = html |> Floki.parse_document!() |> Floki.find("#poll-history") |> Floki.text()

    assert history =~ "by an organiser"
    refute history =~ user.email
  end

  test "a deleted account is named as such", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    Repo.update_all(HistoryEntry, set: [user_id: nil])

    assert show(conn, project, poll) =~ "deleted account"
  end

  test "an open date poll records its settings and nothing about answers", context do
    %{conn: conn, project: project} = context
    open_polls_ready!(project)
    # As the form creates it: an open poll has no reminders
    poll = open_poll!(project, %{"time_zone" => "Etc/UTC", "reminders_enabled" => "false"})

    response =
      respond!(poll, "Zenobia", %{"email" => "zoe@example.org", "wants_date" => "true"})

    :ok = Open.confirm_email(poll, response.id)

    options =
      for {option, index} <- Enum.with_index(poll.options), into: %{} do
        {to_string(index),
         %{
           "id" => to_string(option.id),
           "date" => Calendar.strftime(option.starts_at, "%Y-%m-%d"),
           "start" => Calendar.strftime(option.starts_at, "%H:%M")
         }}
      end

    params = %{
      "title" => poll.title,
      "time_zone" => poll.time_zone,
      "closes_at_local" => Calendar.strftime(poll.closes_at, "%Y-%m-%dT%H:%M"),
      "options" => options,
      "open" => %{"max_responses" => "50"}
    }

    put(conn, Routes.poll_path(conn, :update, project.id, poll.id), %{"poll" => params})
    post(conn, "/projects/#{project.id}/polls/#{poll.id}/public_link")
    post(conn, "/projects/#{project.id}/polls/#{poll.id}/open_answers/delete")

    assert [renewed, edited] = poll |> History.list() |> elem(0)
    assert renewed.action == "link_renewed"
    assert renewed.details == %{}
    assert edited.action == "edited"
    assert edited.details["fields"] == ["max_responses"]

    html = show(conn, project, poll)
    assert html =~ ~s(id="poll-history")
    assert html =~ "New public link"
    assert html =~ "Changed: Maximum number of answers"
  end

  test "the number of people told the date of an open poll is not recorded", context do
    %{conn: conn, project: project} = context
    open_polls_ready!(project)
    poll = open_poll!(project, %{"time_zone" => "Etc/UTC"})

    response =
      respond!(poll, "Zenobia", %{"email" => "zoe@example.org", "wants_date" => "true"})

    :ok = Open.confirm_email(poll, response.id)
    [option | _] = poll.options

    conn =
      post(conn, Routes.poll_path(conn, :post_fix, project.id, poll.id), %{
        "option_id" => to_string(option.id),
        "inform" => "true"
      })

    assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "1 person is being informed"
    assert [fixed] = poll |> History.list() |> elem(0)
    assert fixed.action == "date_fixed"
    assert fixed.details == %{"informed" => 0}
  end
end
