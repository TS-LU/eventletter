defmodule KeilaWeb.PollControllerTest do
  use KeilaWeb.ConnCase

  alias Keila.Polls
  alias Keila.Repo
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {u1, u2} = with_seed()
    {conn, project} = with_login_and_project(conn, user: u1)
    sender = insert!(:mailings_sender, project_id: project.id)
    %{conn: conn, project: project, sender: sender, other_user: u2}
  end

  defp format(option, poll), do: KeilaWeb.PollView.format_option(option, poll)

  defp create_poll(conn, project, extra \\ %{}) do
    params =
      Map.merge(
        %{
          "title" => "Next board meeting",
          "time_zone" => "Europe/Luxembourg",
          "closes_at_local" => "2099-02-20T12:00",
          "options" => %{
            "0" => %{"date" => "2099-03-02", "start" => "19:30", "end" => "21:00"},
            "1" => %{"date" => "2099-03-03", "start" => "", "end" => ""},
            "2" => %{"date" => "", "start" => "", "end" => ""}
          }
        },
        extra
      )

    conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})
    assert "/projects/" <> _ = path = redirected_to(conn)
    Polls.get_project_poll(project.id, path |> String.split("/") |> List.last())
  end

  test "index, menu entry and new form", %{conn: conn, project: project} do
    body = conn |> get(Routes.poll_path(conn, :index, project.id)) |> html_response(200)
    assert body =~ "Polls"
    assert body =~ "No polls here yet."

    body = conn |> get(Routes.poll_path(conn, :new, project.id)) |> html_response(200)
    assert body =~ ~s|name="poll[options][0][date]"|
  end

  test "creating a poll converts local dates to UTC", %{conn: conn, project: project} do
    poll = create_poll(conn, project)

    assert [first, second] = poll.options
    assert first.starts_at == ~U[2099-03-02 18:30:00Z]
    assert first.ends_at == ~U[2099-03-02 20:00:00Z]
    refute first.all_day
    assert second.all_day
    assert second.starts_at == ~U[2099-03-02 23:00:00Z]
    assert poll.closes_at == ~U[2099-02-20 11:00:00Z]

    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    assert body =~ "Next board meeting"
    assert body =~ "Open for answers"
  end

  test "the organiser email is off until it is ticked", %{conn: conn, project: project} do
    body = conn |> get(Routes.poll_path(conn, :new, project.id)) |> html_response(200)
    ticked_box = ~r/<input[^>]*checked[^>]*name="poll\[notify_organizers\]"/
    assert body =~ ~s|name="poll[notify_organizers]"|
    refute body =~ ticked_box

    poll = create_poll(conn, project)
    refute poll.notify_organizers

    line = "The organisers get an email about new answers."
    show = Routes.poll_path(conn, :show, project.id, poll.id)
    refute conn |> get(show) |> html_response(200) =~ line

    update = Routes.poll_path(conn, :update, project.id, poll.id)

    options =
      for {option, index} <- Enum.with_index(poll.options), into: %{} do
        {to_string(index), %{"id" => to_string(option.id), "date" => "2099-03-0#{index + 2}"}}
      end

    params = %{"title" => poll.title, "time_zone" => "Europe/Luxembourg", "options" => options}
    ticked = Map.put(params, "notify_organizers", "true")
    put(conn, update, %{"poll" => ticked})

    assert Polls.get_poll(poll.id).notify_organizers
    edit = Routes.poll_path(conn, :edit, project.id, poll.id)
    assert conn |> get(edit) |> html_response(200) =~ ticked_box
    assert conn |> get(show) |> html_response(200) =~ line

    {:ok, opened} = Polls.open_poll(Polls.get_poll(poll.id))
    assert conn |> get(show) |> html_response(200) =~ line

    {:ok, _} = Polls.close_poll(opened)
    refute conn |> get(show) |> html_response(200) =~ line
  end

  test "the organiser email switch of a helper list", %{conn: conn, project: project} do
    path = Routes.poll_path(conn, :new, project.id) <> "?kind=helpers"
    body = conn |> get(path) |> html_response(200)

    positions =
      for text <- [
            "a reminder on the day before their shift",
            "Email the organisers about new answers",
            "Belongs to the event"
          ] do
        {position, _length} = :binary.match(body, text)
        position
      end

    assert positions == Enum.sort(positions)
  end

  test "an invalid date row shows the form again", %{conn: conn, project: project} do
    params = %{
      "title" => "Meeting",
      "time_zone" => "Europe/Luxembourg",
      "options" => %{"0" => %{"date" => "2099-03-02", "start" => "20:00", "end" => "19:00"}}
    }

    conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})
    assert html_response(conn, 200) =~ "the end must be after the start"
  end

  test "editing keeps the options and their answers", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    [contact] = insert_n!(:contact, 1, fn _ -> [project_id: project.id] end)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [participant] = Polls.get_poll_participants(poll)
    [first, second] = poll.options
    {:ok, _} = Polls.answer(participant, %{to_string(first.id) => "yes"})

    body = conn |> get(Routes.poll_path(conn, :edit, project.id, poll.id)) |> html_response(200)
    assert body =~ ~s|value="#{first.id}"|

    params = %{
      "title" => "Board meeting",
      "time_zone" => "Europe/Luxembourg",
      "options" => %{
        "0" => %{
          "id" => to_string(first.id),
          "date" => "2099-03-02",
          "start" => "19:30",
          "end" => "21:00"
        },
        "1" => %{"id" => to_string(second.id), "date" => ""},
        "2" => %{"date" => "2099-03-05", "start" => "18:00"}
      }
    }

    conn = put(conn, Routes.poll_path(conn, :update, project.id, poll.id), %{"poll" => params})
    assert redirected_to(conn) =~ "/polls/"

    poll = Polls.get_poll(poll.id)
    assert poll.title == "Board meeting"
    assert [kept, added] = poll.options
    assert kept.id == first.id
    assert added.starts_at == ~U[2099-03-05 17:00:00Z]
    assert Polls.totals(poll)[to_string(first.id)].yes == 1
  end

  test "the time of a date with answers cannot be changed", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    [contact] = insert_n!(:contact, 1, fn _ -> [project_id: project.id] end)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [participant] = Polls.get_poll_participants(poll)
    [first, second] = poll.options
    {:ok, _} = Polls.answer(participant, %{to_string(first.id) => "yes"})

    body = conn |> get(Routes.poll_path(conn, :edit, project.id, poll.id)) |> html_response(200)
    assert body =~ "This date already has answers"

    params = %{
      "title" => "Next board meeting",
      "time_zone" => "Europe/Luxembourg",
      "options" => %{
        "0" => %{
          "id" => to_string(first.id),
          "date" => "2099-03-02",
          "start" => "20:30",
          "end" => "21:00"
        },
        "1" => %{"id" => to_string(second.id), "date" => "2099-03-04"}
      }
    }

    conn1 = put(conn, Routes.poll_path(conn, :update, project.id, poll.id), %{"poll" => params})
    assert html_response(conn1, 200) =~ "Add a new date instead"

    poll = Polls.get_poll(poll.id)
    assert [kept, unchanged] = poll.options
    assert kept.starts_at == ~U[2099-03-02 18:30:00Z]
    assert unchanged.starts_at == second.starts_at
    assert Polls.totals(poll)[to_string(first.id)].yes == 1

    # A date without answers can still be moved.
    params = put_in(params, ["options", "0", "start"], "19:30")
    conn2 = put(conn, Routes.poll_path(conn, :update, project.id, poll.id), %{"poll" => params})
    assert redirected_to(conn2) =~ "/polls/"
    assert [_, moved] = Polls.get_poll(poll.id).options
    assert moved.starts_at == ~U[2099-03-03 23:00:00Z]
  end

  test "date rows in an unexpected shape are refused", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    [first, _] = poll.options

    for options <- [
          %{"abc" => %{"date" => "2099-03-09", "start" => "18:00"}},
          %{"0" => %{"date" => %{"x" => "1"}}},
          %{"0" => %{"id" => to_string(first.id), "date" => "2099-03-09", "start" => ["18:00"]}},
          %{"0" => "2099-03-09"},
          "2099-03-09"
        ] do
      params = %{"title" => "Changed", "time_zone" => "Europe/Luxembourg", "options" => options}

      conn1 = put(conn, Routes.poll_path(conn, :update, project.id, poll.id), %{"poll" => params})
      assert html_response(conn1, 400) =~ "The form could not be read"

      conn2 = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})
      assert html_response(conn2, 400) =~ "The form could not be read"
    end

    unchanged = Polls.get_poll(poll.id)
    assert unchanged.title == "Next board meeting"
    assert unchanged.options == poll.options
    assert [_] = Polls.list_project_polls(project.id)
  end

  test "invite, open, close, create event and archive", %{
    conn: conn,
    project: project,
    sender: sender
  } do
    poll = create_poll(conn, project, %{"sender_id" => sender.id})
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    segment = insert!(:contacts_segment, project_id: project.id, filter: %{})

    body =
      conn
      |> get(Routes.poll_path(conn, :invite, project.id, poll.id),
        segment_ids: [segment.id],
        preview: "true"
      )
      |> html_response(200)

    assert body =~ "2 contacts will be added"

    conn2 =
      post(conn, Routes.poll_path(conn, :add_participants, project.id, poll.id), %{
        "contact_ids" => Enum.map(contacts, & &1.id)
      })

    assert redirected_to(conn2) =~ poll.id
    assert [p1, p2] = Polls.get_poll_participants(poll)

    conn |> post(Routes.poll_path(conn, :open, project.id, poll.id)) |> redirected_to()
    poll = Polls.get_poll(poll.id)
    assert poll.state == :open

    [first, second] = poll.options
    {:ok, _} = Polls.answer(p1, %{to_string(first.id) => "no", to_string(second.id) => "yes"})

    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    assert body =~ "poll-results"
    assert body =~ "✓"

    conn
    |> delete(Routes.poll_path(conn, :remove_participant, project.id, poll.id, p2.id))
    |> redirected_to()

    assert [_] = Polls.get_poll_participants(poll)

    conn
    |> post(Routes.poll_path(conn, :close, project.id, poll.id), %{"option_id" => second.id})
    |> redirected_to()

    poll = Polls.get_poll(poll.id)
    assert poll.state == :closed
    assert poll.chosen_option_id == second.id

    conn3 = post(conn, Routes.poll_path(conn, :create_event, project.id, poll.id))
    poll = Polls.get_poll(poll.id)
    assert poll.event_id
    assert redirected_to(conn3) == Routes.event_path(conn, :show, project.id, poll.event_id)

    conn |> post(Routes.poll_path(conn, :archive, project.id, poll.id)) |> redirected_to()
    assert Polls.get_poll(poll.id).state == :archived
  end

  test "a closed poll is deleted after a question with the number of answers", context do
    %{conn: conn, project: project} = context
    poll = create_poll(conn, project, %{"allow_remarks" => "true"})
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, _} = Polls.open_poll(poll)
    [participant | _] = Polls.get_poll_participants(poll)
    {:ok, _} = Polls.answer(participant, %{to_string(hd(poll.options).id) => "yes"})

    show = Routes.poll_path(conn, :show, project.id, poll.id)
    refute conn |> get(show) |> html_response(200) =~ ~s(data-test="poll-delete")

    # Running polls stay, also when the request is sent without the button
    delete = Routes.poll_path(conn, :delete, project.id, poll.id)
    assert conn |> delete(delete) |> redirected_to() == show
    assert Polls.get_poll(poll.id)

    {:ok, _} = Polls.close_poll(Polls.get_poll(poll.id))
    body = conn |> get(show) |> html_response(200)
    assert body =~ "Delete this poll with 1 answer? The poll and the answer go to the trash."
    assert body =~ "Remarks are deleted at once."

    conn = delete(conn, delete)
    assert redirected_to(conn) == Routes.poll_path(conn, :index, project.id)
    assert Phoenix.Flash.get(conn.assigns.flash, :info) == "The poll is in the trash."
    refute Polls.get_poll(poll.id)
  end

  test "results grid with totals, sorting and remarks", %{conn: conn, project: project} do
    poll = create_poll(conn, project, %{"allow_remarks" => "true"})

    contacts =
      for name <- ["Anna", "Ben", "Carla"],
          do: insert!(:contact, project_id: project.id, first_name: name, last_name: "Grid")

    {:ok, 3} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    [p1, p2, _p3] = Polls.get_poll_participants(poll)
    [first, second] = poll.options
    {a, b} = {to_string(first.id), to_string(second.id)}

    {:ok, _} = Polls.answer_all(p1, %{a => "no", b => "yes"}, remark: "after 8 pm")
    {:ok, _} = Polls.enter_answers(poll, p2, %{b => "maybe"})

    show = Routes.poll_path(conn, :show, project.id, poll.id)
    body = conn |> get(show) |> html_response(200)
    assert body =~ "3 people on the list"
    assert body =~ "1 answer open"
    assert body =~ "entered by an organiser"
    assert body =~ "“after 8 pm”"
    assert body =~ "best date"
    assert body =~ "not invited yet"
    assert body =~ ~s(id="poll-result-cards")

    [_, cards] = String.split(body, ~s(id="poll-result-cards"), parts: 2)
    {card_a, _} = :binary.match(cards, format(first, poll))
    {card_b, _} = :binary.match(cards, format(second, poll))
    assert card_a < card_b

    [_, grid] = String.split(body, ~s(id="poll-results"), parts: 2)
    {pos_a, _} = :binary.match(grid, format(first, poll))
    {pos_b, _} = :binary.match(grid, format(second, poll))
    assert pos_a < pos_b

    body = conn |> get(show <> "?sort=agreement") |> html_response(200)
    [_, cards] = String.split(body, ~s(id="poll-result-cards"), parts: 2)
    {card_a, _} = :binary.match(cards, format(first, poll))
    {card_b, _} = :binary.match(cards, format(second, poll))
    assert card_b < card_a

    [_, grid] = String.split(body, ~s(id="poll-results"), parts: 2)
    {pos_a, _} = :binary.match(grid, format(first, poll))
    {pos_b, _} = :binary.match(grid, format(second, poll))
    assert pos_b < pos_a
  end

  test "organisers enter answers for someone", %{conn: conn, project: project} do
    poll = create_poll(conn, project, %{"allow_remarks" => "true"})
    contact = insert!(:contact, project_id: project.id, first_name: "Dora", last_name: "Phone")
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [participant] = Polls.get_poll_participants(poll)
    [first, second] = poll.options

    path = Routes.poll_path(conn, :edit_answers, project.id, poll.id, participant.id)
    body = conn |> get(path) |> html_response(200)
    assert body =~ "Answers of Dora Phone"
    assert body =~ "the person gets no email"
    assert body =~ ~s(name="remark")

    conn2 =
      post(conn, Routes.poll_path(conn, :save_answers, project.id, poll.id, participant.id), %{
        "shown" => Jason.encode!(Polls.shown_options(poll)),
        "answers" => %{to_string(first.id) => "yes"},
        "remark" => "called on Monday"
      })

    assert redirected_to(conn2) == Routes.poll_path(conn, :show, project.id, poll.id)
    participant = Polls.get_participant(participant.id)
    assert participant.entered_by_organiser
    assert participant.remark == "called on Monday"

    assert Polls.answers_of(participant) == %{
             to_string(first.id) => :yes,
             to_string(second.id) => :no
           }

    assert Repo.aggregate(Keila.Polls.Notification, :count) == 0

    conn3 =
      post(conn, Routes.poll_path(conn, :save_answers, project.id, poll.id, participant.id), %{
        "shown" => Jason.encode!(Polls.shown_options(poll)),
        "answers" => %{to_string(first.id) => "perhaps"}
      })

    assert html_response(conn3, 422) =~ "The answers could not be saved."
  end

  test "no answers entered in anonymous polls", %{conn: conn, project: project} do
    poll = create_poll(conn, project, %{"anonymous" => "true"})
    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [participant] = Polls.get_poll_participants(poll)

    body =
      conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)

    refute body =~ "Enter answers"

    conn2 = get(conn, Routes.poll_path(conn, :edit_answers, project.id, poll.id, participant.id))
    assert redirected_to(conn2) == Routes.poll_path(conn, :show, project.id, poll.id)

    conn3 =
      post(conn, Routes.poll_path(conn, :save_answers, project.id, poll.id, participant.id), %{
        "answers" => %{}
      })

    assert redirected_to(conn3) == Routes.poll_path(conn, :show, project.id, poll.id)
    assert is_nil(Polls.get_participant(participant.id).answered_at)
  end

  test "sending the invitations", %{conn: conn, project: project, sender: sender} do
    poll = create_poll(conn, project, %{"sender_id" => sender.id})
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)

    show = Routes.poll_path(conn, :show, project.id, poll.id)
    body = conn |> get(show) |> html_response(200)
    assert body =~ "Send invitation to 2 people"
    assert body =~ "not invited yet"

    conn2 = post(conn, Routes.poll_path(conn, :send_invitations, project.id, poll.id))
    assert redirected_to(conn2) == show
    assert Repo.aggregate(Keila.Polls.Notification, :count) == 2

    body = conn |> get(show) |> html_response(200)
    refute body =~ ~s(data-test="send-poll-invitations")
    refute body =~ "not invited yet"
  end

  test "reminding now from the results page", %{conn: conn, project: project, sender: sender} do
    poll = create_poll(conn, project, %{"sender_id" => sender.id})
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    {:ok, 2} = Polls.Mailer.send_invitations(poll)

    show = Routes.poll_path(conn, :show, project.id, poll.id)
    body = conn |> get(show) |> html_response(200)
    assert body =~ "Remind 2 people now"

    conn2 = post(conn, Routes.poll_path(conn, :remind_now, project.id, poll.id))
    assert redirected_to(conn2) == show
    assert Phoenix.Flash.get(conn2.assigns.flash, :info) =~ "2 reminders are being sent."

    body = conn |> get(show) |> html_response(200)
    refute body =~ ~s(id="poll-remind-now")
  end

  test "people who were not invited are not counted as invited", %{
    conn: conn,
    project: project
  } do
    poll = create_poll(conn, project)
    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [first | _] = poll.options

    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    assert body =~ "1 person on the list"
    assert body =~ "0 invitations sent"
    assert body =~ "1 answer open"
    refute body =~ "invited people"

    fix = Routes.poll_path(conn, :fix, project.id, poll.id, option_id: first.id)
    body = conn |> get(fix) |> html_response(200)
    assert body =~ "there is nobody to tell"

    counts = Polls.participant_counts([poll])[poll.id]
    assert %{total: 1, invited: 0, answered: 0} = counts
    refute body =~ "Tell all 0"
  end

  test "fixing the date in one step", %{conn: conn, project: project, sender: sender} do
    poll = create_poll(conn, project, %{"sender_id" => sender.id})
    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    {:ok, 2} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
    {:ok, poll} = Polls.open_poll(poll)
    {:ok, 2} = Polls.Mailer.send_invitations(poll)
    [participant | _] = Polls.get_poll_participants(poll)
    [first, second] = poll.options
    {:ok, _} = Polls.answer(participant, %{to_string(second.id) => "yes"})

    show = Routes.poll_path(conn, :show, project.id, poll.id)
    fix = Routes.poll_path(conn, :fix, project.id, poll.id, option_id: second.id)
    assert conn |> get(show) |> html_response(200) =~ "Choose this date"

    body = conn |> get(fix) |> html_response(200)
    assert body =~ format(second, poll)
    assert body =~ "Can come"
    assert body =~ "Tell all 2 invited people the date by email"
    assert body =~ ~s(name="create_event")

    unknown = Routes.poll_path(conn, :fix, project.id, poll.id, option_id: "x")
    assert redirected_to(get(conn, unknown)) == show

    conn2 =
      post(conn, Routes.poll_path(conn, :post_fix, project.id, poll.id), %{
        "option_id" => to_string(second.id),
        "create_event" => "true"
      })

    fixed = Polls.get_poll(poll.id)
    assert fixed.state == :closed
    assert fixed.chosen_option_id == second.id
    assert redirected_to(conn2) == Routes.event_path(conn, :show, project.id, fixed.event_id)
    assert Repo.aggregate(Keila.Polls.Notification, :count) == 2

    # Another date afterwards: only close and inform.
    conn3 =
      post(conn, Routes.poll_path(conn, :post_fix, project.id, poll.id), %{
        "option_id" => to_string(first.id),
        "inform" => "true"
      })

    assert redirected_to(conn3) == show
    assert Phoenix.Flash.get(conn3.assigns.flash, :info) =~ "2 people are being informed"
    assert Polls.get_poll(poll.id).chosen_option_id == first.id
    assert Repo.aggregate(Keila.Polls.Notification, :count) == 4
  end

  test "creating a poll with invitees leads to the preview", %{
    conn: conn,
    project: project,
    sender: sender
  } do
    insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)

    {:ok, segment} =
      Keila.Contacts.create_segment(project.id, %{"name" => "Members", "filter" => %{}})

    body = conn |> get(Routes.poll_path(conn, :new, project.id)) |> html_response(200)
    assert body =~ "Members"
    assert body =~ "More options"
    assert body =~ "data-poll-row-template"
    assert body =~ ~s(name="poll[closes_at_local]")

    params = %{
      "title" => "Summer party",
      "time_zone" => "Europe/Luxembourg",
      "sender_id" => sender.id,
      "closes_at_local" => "2099-02-20T12:00",
      "segment_ids" => [segment.id],
      "options" => %{"0" => %{"date" => "2099-03-02", "start" => "19:30"}}
    }

    conn2 =
      post(conn, Routes.poll_path(conn, :create, project.id), %{
        "poll" => params,
        "next" => "preview"
      })

    assert "/projects/" <> _ = path = redirected_to(conn2)
    assert path =~ "/preview"
    [poll] = Polls.list_project_polls(project.id)
    assert length(Polls.get_poll_participants(poll)) == 2

    body = conn |> get(path) |> html_response(200)
    assert body =~ "Date poll: Summer party"
    assert body =~ "2 people get the invitation."
    assert body =~ "Start the poll and invite 2 people"

    test_path = Routes.poll_path(conn, :test_email, project.id, poll.id)
    conn3 = post(conn, test_path, %{"kind" => "invitation"})
    assert Phoenix.Flash.get(conn3.assigns.flash, :info) =~ "A test email is being sent"

    conn4 = post(conn, Routes.poll_path(conn, :start, project.id, poll.id))
    assert redirected_to(conn4) == Routes.poll_path(conn, :show, project.id, poll.id)
    assert Phoenix.Flash.get(conn4.assigns.flash, :info) =~ "2 invitations are being sent"
    assert Polls.get_poll(poll.id).state == :open
    assert Repo.aggregate(Keila.Polls.Notification, :count) == 2

    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    assert body =~ "Running"
  end

  test "the poll does not start while the check finds a problem", %{
    conn: conn,
    project: project
  } do
    poll = create_poll(conn, project)
    preview = Routes.poll_path(conn, :preview, project.id, poll.id)

    body = conn |> get(preview) |> html_response(200)
    assert body =~ "Nobody is waiting for an invitation"
    refute body =~ ~s(id="poll-start")

    conn2 = post(conn, Routes.poll_path(conn, :start, project.id, poll.id))
    assert redirected_to(conn2) == preview
    assert Polls.get_poll(poll.id).state == :draft
  end

  test "confirmations use data-confirm instead of inline scripts", %{
    conn: conn,
    project: project
  } do
    poll = create_poll(conn, project)
    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    assert body =~ ~s(data-confirm="Delete this draft?")
    refute body =~ "onsubmit"
    assert body =~ "Preview and invite"
  end

  test "CSV export with answers and totals", %{conn: conn, project: project, sender: sender} do
    Keila.ExportHelpers.instance_exports("full")
    poll = create_poll(conn, project, %{"sender_id" => sender.id})
    contact = insert!(:contact, project_id: project.id, email: "anna@example.org")
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [participant] = Polls.get_poll_participants(poll)
    [first, second] = poll.options

    {:ok, _} =
      Polls.answer(participant, %{to_string(first.id) => "yes", to_string(second.id) => "no"})

    path = Routes.poll_path(conn, :export, project.id, poll.id)
    conn2 = get(conn, path, %{"purpose" => "proof"})
    csv = response(conn2, 200)
    assert get_resp_header(conn2, "content-type") |> hd() =~ "text/csv"

    [header, row, yes, _maybe, no] = String.split(csv, "\r\n", trim: true)

    assert header ==
             "\uFEFFemail,first_name,last_name,invited_at,answered_at,entered_by_organiser,remark,2099-03-02 19:30-21:00,2099-03-03"

    assert row =~ ~r/^anna@example.org,.*,false,,yes,no$/
    assert yes == "total_yes,,,,,,,1,0"
    assert no == "total_no,,,,,,,0,1"

    xlsx = get(conn, path, %{"purpose" => "accounting", "format" => "xlsx"})
    assert <<"PK", _::binary>> = response(xlsx, 200)

    assert [%{purpose: "accounting", subject: "poll_results"}, %{purpose: "proof"}] =
             Keila.Exports.list_log(project.id)
  end

  test "CSV export is limited to admins", %{other_user: other_user} do
    {conn, project} = with_login_and_project(build_conn(), user: other_user)
    poll = create_poll(conn, project)

    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    refute body =~ ~s(data-test="poll-export")

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.poll_path(conn, :export, project.id, poll.id))
    end
  end

  test "use as new poll", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    refute body =~ ~s(data-test="poll-copy")

    {:ok, poll} = Polls.open_poll(poll)
    {:ok, poll} = Polls.close_poll(poll)
    body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
    assert body =~ ~s(data-test="poll-copy")

    conn = post(conn, Routes.poll_path(conn, :copy, project.id, poll.id))
    assert "/projects/" <> _ = path = redirected_to(conn)
    assert path =~ "/edit"
    copy_id = path |> String.split("/") |> Enum.at(-2)
    copy = Polls.get_project_poll(project.id, copy_id)
    assert copy.state == :draft
    assert copy.title == "Next board meeting"
    assert copy.options == []
  end

  describe "the best date" do
    defp answered_poll(conn, project, answers) do
      poll = create_poll(conn, project)
      contacts = insert_n!(:contact, length(answers), fn _ -> [project_id: project.id] end)
      {:ok, _} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
      {:ok, _} = Polls.open_poll(poll)
      poll = Polls.get_poll(poll.id)
      ids = Enum.map(poll.options, &to_string(&1.id))

      for {participant, given} <- Enum.zip(Polls.get_poll_participants(poll), answers),
          do: {:ok, _} = Polls.answer_all(participant, Map.new(Enum.zip(ids, given)))

      poll
    end

    defp page(conn, project, poll) do
      conn
      |> get(Routes.poll_path(conn, :show, project.id, poll.id))
      |> html_response(200)
      |> Floki.parse_document!()
    end

    defp selected(page), do: Floki.attribute(page, "#poll-close-option option[selected]", "value")

    test "is explained, preselected and compared when another one is chosen", %{
      conn: conn,
      project: project
    } do
      poll = answered_poll(conn, project, [["yes", "yes"], ["no", "yes"]])
      [a, b] = poll.options
      page = page(conn, project, poll)

      box = page |> Floki.find("#poll-recommendation") |> Floki.text()
      assert box =~ "Best date so far"
      assert box =~ format(b, poll)
      assert box =~ "Most yes: 2. The next best date has 1."
      assert selected(page) == [to_string(b.id)]

      sentence = fn option ->
        conn
        |> get(Routes.poll_path(conn, :fix, project.id, poll.id, option_id: option.id))
        |> html_response(200)
        |> Floki.parse_document!()
        |> Floki.find("#poll-fix-comparison")
        |> Floki.text()
      end

      assert sentence.(b) == "Most yes: 2. The next best date has 1."
      assert sentence.(a) == "#{format(b, poll)} has more yes: 2 instead of 1."

      {:ok, _} = Polls.close_poll(poll, a.id)
      page = page(conn, project, poll)
      assert Floki.find(page, "#poll-recommendation") == []
      assert Floki.text(page) =~ "Highlighted: most yes"
      assert selected(page) == [to_string(a.id)]
    end

    test "is not preselected when several dates are equally good", %{conn: conn, project: project} do
      poll = answered_poll(conn, project, [["yes", "no"], ["no", "yes"]])
      page = page(conn, project, poll)

      assert page |> Floki.find("#poll-recommendation") |> Floki.text() =~
               "2 dates are equally good."

      assert selected(page) == []
    end

    test "is missing while nobody can come", %{conn: conn, project: project} do
      poll = answered_poll(conn, project, [["no", "no"]])
      assert conn |> page(project, poll) |> Floki.find("#poll-recommendation") == []
    end
  end

  test "poll cards show the deadline and the best date so far", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    [participant] = Polls.get_poll_participants(poll)
    [first, second] = poll.options
    {:ok, _} = Polls.answer(participant, %{to_string(second.id) => "yes"})

    body = conn |> get(Routes.poll_path(conn, :index, project.id)) |> html_response(200)
    assert body =~ "1 of 1 answered"
    assert body =~ ~s(data-test="poll-card-deadline")
    assert body =~ "Best date so far: " <> format(second, poll)

    {:ok, _} = Polls.close_poll(poll, first.id)
    body = conn |> get(Routes.poll_path(conn, :index, project.id)) |> html_response(200)
    refute body =~ ~s(data-test="poll-card-deadline")
    assert body =~ "Chosen date: " <> format(first, poll)
  end

  test "choosing a different date after the event invitation points to the event", %{
    conn: conn,
    project: project
  } do
    poll = create_poll(conn, project)
    {:ok, poll} = Polls.open_poll(poll)
    [first, second] = poll.options
    {:ok, %{event: event}} = Polls.fix_date(poll, first.id, [create_event: true], :system)

    path = Routes.poll_path(conn, :fix, project.id, poll.id, option_id: second.id)
    body = conn |> get(path) |> html_response(200)
    assert body =~ ~s(data-test="poll-fix-previous")
    assert body =~ ~s(data-test="poll-fix-moves-event")
    refute body =~ ~s(data-test="poll-fix-event-invited")

    event
    |> Ecto.Changeset.change(invitations_sent_at: DateTime.truncate(DateTime.utc_now(), :second))
    |> Repo.update!()

    body = conn |> get(path) |> html_response(200)
    assert body =~ ~s(data-test="poll-fix-event-invited")
    assert body =~ Routes.event_path(conn, :edit, project.id, event.id)
    refute body =~ ~s(id="poll-fix")

    conn =
      post(conn, Routes.poll_path(conn, :post_fix, project.id, poll.id), %{
        "option_id" => second.id
      })

    assert redirected_to(conn) == Routes.poll_path(conn, :show, project.id, poll.id)
    assert to_string(Polls.get_poll(poll.id).chosen_option_id) == to_string(first.id)
  end

  test "deleting a draft", %{conn: conn, project: project} do
    poll = create_poll(conn, project)
    conn = delete(conn, Routes.poll_path(conn, :delete, project.id, poll.id))
    assert redirected_to(conn) == Routes.poll_path(conn, :index, project.id)
    assert is_nil(Polls.get_poll(poll.id))
  end

  test "polls of other projects are not found", %{
    conn: conn,
    project: project,
    other_user: other_user
  } do
    poll = create_poll(conn, project)
    {conn2, other} = with_login_and_project(build_conn(), user: other_user)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn2, Routes.poll_path(conn2, :show, other.id, poll.id))
    end

    assert_raise KeilaWeb.NotFoundError, fn ->
      post(conn2, Routes.poll_path(conn2, :close, other.id, poll.id))
    end
  end

  describe "\"if need be\" of a date poll" do
    defp with_person(poll, project) do
      contact = insert!(:contact, project_id: project.id)
      {:ok, 1} = Polls.add_participants(poll, [contact.id])
      {:ok, _} = Polls.open_poll(poll)
      [participant] = Polls.get_poll_participants(poll)
      participant
    end

    defp maybe_box(body),
      do:
        body
        |> Floki.parse_document!()
        |> Floki.find(~s|input[type="checkbox"][name="poll[allow_maybe]"]|)

    test "is offered by default, only for date polls", %{conn: conn, project: project} do
      form = fn kind ->
        conn |> get(Routes.poll_path(conn, :new, project.id, kind: kind)) |> html_response(200)
      end

      assert [box] = maybe_box(form.("date"))
      assert Floki.attribute(box, "checked") != []
      for kind <- ["vote", "choice", "helpers"], do: assert(maybe_box(form.(kind)) == [])

      assert create_poll(conn, project).allow_maybe
      refute create_poll(conn, project, %{"allow_maybe" => "false"}).allow_maybe
    end

    test "is a sentence once somebody has answered", %{conn: conn, project: project} do
      poll = create_poll(conn, project, %{"allow_maybe" => "false"})
      person = with_person(poll, project)
      edit = Routes.poll_path(conn, :edit, project.id, poll.id)
      assert [_] = conn |> get(edit) |> html_response(200) |> maybe_box()

      {:ok, _} = Polls.answer_all(person, %{to_string(hd(poll.options).id) => "yes"})

      body = conn |> get(edit) |> html_response(200)
      assert maybe_box(body) == []
      assert body =~ "Possible answers: Yes, No."

      # A form opened before the answer came in
      conn =
        put(conn, Routes.poll_path(conn, :update, project.id, poll.id), %{
          "poll" => %{"title" => "New title", "allow_maybe" => "true"}
        })

      body = html_response(conn, 200)
      assert body =~ "Someone has answered in the meantime"
      assert body =~ "New title"
      assert body =~ "Possible answers: Yes, No."
      assert %{allow_maybe: false, title: "Next board meeting"} = Polls.get_poll(poll.id)
    end

    test "is left out of the results, the entry form and the date page", %{
      conn: conn,
      project: project
    } do
      poll = create_poll(conn, project, %{"allow_maybe" => "false"})
      person = with_person(poll, project)
      [a, b] = Enum.map(poll.options, &to_string(&1.id))
      entry = Routes.poll_path(conn, :edit_answers, project.id, poll.id, person.id)
      refute conn |> get(entry) |> html_response(200) =~ ~s|value="maybe"|

      save = Routes.poll_path(conn, :save_answers, project.id, poll.id, person.id)
      shown = Jason.encode!(Polls.shown_options(Polls.get_poll(poll.id)))
      params = %{"shown" => shown, "answers" => %{a => "yes", b => "maybe"}}
      body = conn |> post(save, params) |> html_response(422)
      assert body =~ "“If need be” is no longer available in this poll."
      assert body =~ "poll-date-#{b}-again"
      refute body =~ "poll-date-#{a}-again"

      page = Floki.parse_document!(body)
      assert [_, _] = Floki.find(page, ~s|input[name="answers[#{b}]"][required]|)
      assert [] = Floki.find(page, ~s|input[name="answers[#{a}]"][required]|)

      {:ok, _} = Polls.answer_all(person, %{a => "yes"})

      body = conn |> get(Routes.poll_path(conn, :show, project.id, poll.id)) |> html_response(200)
      assert body =~ "Most yes: 1. The next best date has 0."
      assert body =~ "Yes: 1 · No: 0"
      refute body =~ ~r/if need be/i

      fix = Routes.poll_path(conn, :fix, project.id, poll.id, option_id: a)
      body = conn |> get(fix) |> html_response(200)
      assert body =~ "Can come"
      assert body =~ "sm:grid-cols-3"
      refute body =~ "Can come if need be"
    end
  end

  test "tells when the answers are deleted and what stayed", %{conn: conn, project: project} do
    Keila.ExportHelpers.instance_exports("full")
    contact = insert!(:contact, project_id: project.id, first_name: "Jane")

    {:ok, poll} =
      Keila.Polls.create_poll(project.id, %{
        "title" => "Hike",
        "anonymous" => true,
        "options" => [%{"starts_at" => ~U[2030-05-01 18:00:00Z]}]
      })

    {:ok, 1} = Keila.Polls.add_participants(poll, [contact.id])
    {:ok, _} = Keila.Polls.open_poll(poll)
    show = Routes.poll_path(conn, :show, project.id, poll.id)
    note = fn -> conn |> get(show) |> html_response(200) |> Floki.parse_document!() end
    text = fn -> note.() |> Floki.find("#poll-retention") |> Floki.text() end

    assert text.() =~ "deleted 12 months after you close it"

    {:ok, poll} = Keila.Polls.close_poll(Keila.Polls.get_poll(poll.id))
    later = DateTime.shift(poll.closed_at, month: 12)
    date = Calendar.strftime(DateTime.shift_zone!(later, poll.time_zone), "%d.%m.%Y")
    assert text.() =~ "deleted after #{date}"

    assert Keila.Polls.Retention.purge(later) == 1
    assert text.() =~ "were deleted on #{date}"
    page = note.()
    refute Floki.text(page) =~ "Jane"
    assert Floki.find(page, "#poll-unanswered") == []
    assert page |> Floki.find("#poll-final-counts") |> Floki.text() =~ "1 person on the list"

    export = get(conn, Routes.poll_path(conn, :export, project.id, poll.id))
    assert redirected_to(export) == show
  end
end
