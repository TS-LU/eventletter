defmodule KeilaWeb.EventQuestionsTest do
  use KeilaWeb.ConnCase, async: false
  use Oban.Testing, repo: Keila.Repo

  import Ecto.Query
  alias Keila.Repo

  alias Keila.Events
  alias Keila.Events.{Answers, Participant}

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{"name" => "Club"})
    sender = insert!(:mailings_sender, project_id: project.id)
    Keila.EventsTestHelper.privacy_ready!(project)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Open day",
        "starts_at" => "2030-06-01T10:00:00Z",
        "sender_id" => sender.id,
        "visibility" => "public",
        "max_guests" => "2",
        "language" => "en",
        "ask_guest_names" => "true",
        "questions" => %{
          "0" => %{"label" => "Meal", "kind" => "choice", "options_text" => "Fish\nVegetarian\n"},
          "1" => %{"label" => "Allergies", "kind" => "text", "health_purpose" => "catering"},
          "2" => %{"label" => "Help with setting up?", "kind" => "yes_no"},
          "3" => %{"label" => "", "kind" => "text"}
        }
      })

    {:ok, event} = Events.open_registration(event, :system)
    %{user: user, project: project, event: event}
  end

  defp ids(event), do: Enum.map(event.questions, & &1.id)

  defp form(event, overrides \\ %{}) do
    [meal, allergies, help] = ids(event)

    Map.merge(
      %{
        "answers" => %{meal => "Fish", allergies => "Nuts", help => "yes"},
        "consents" => %{allergies => "true"},
        "seen" => %{allergies => Answers.fingerprint(Enum.at(event.questions, 1))},
        "guest_names" => "Carol\n\nDan\nEve"
      },
      overrides
    )
  end

  defp participant(project, event) do
    contact = insert!(:contact, project_id: project.id, email: "ada@example.org")
    {:ok, _} = Events.add_participants(event, [contact.id], :system)
    Repo.get_by!(Participant, event_id: event.id, contact_id: contact.id)
  end

  defp accept(participant, form, guests \\ 2),
    do: Events.reply(participant, :accept, guests: guests, answers: form)

  defp reload(participant), do: Repo.get!(Participant, participant.id)

  test "an event keeps only filled rows and at most five questions", %{event: event} do
    assert Enum.map(event.questions, & &1.label) ==
             ["Meal", "Allergies", "Help with setting up?"]

    rows = Map.new(0..5, &{"#{&1}", %{"label" => "Q#{&1}", "kind" => "text"}})
    assert {:error, changeset} = Events.update_event(event, %{"questions" => rows}, :system)
    assert changeset.errors[:questions]

    one_option = %{"0" => %{"label" => "Meal", "kind" => "choice", "options_text" => "Fish"}}
    assert {:error, _} = Events.update_event(event, %{"questions" => one_option}, :system)
  end

  test "answers are cleaned and health needs the consent", context do
    %{project: project, event: event} = context
    [meal, allergies, help] = ids(event)
    ada = participant(project, event)

    {:ok, _} =
      accept(
        ada,
        form(event, %{
          "consents" => %{},
          "answers" => %{meal => "Meat", allergies => "x", help => "no"}
        })
      )

    assert reload(ada).answers == %{help => "no"}
    assert reload(ada).guest_names == ["Carol", "Dan"]

    {:ok, _} = accept(ada, form(event))
    stored = reload(ada).answers
    assert stored[meal] == "Fish"
    assert %{"value" => "Nuts", "consent_at" => at, "consent_version" => _} = stored[allergies]
    assert at
  end

  test "a reply of an organiser keeps the answers, a decline erases them", context do
    %{project: project, event: event, user: user} = context
    ada = participant(project, event)
    {:ok, _} = accept(ada, form(event))

    {:ok, _} = Events.reply(reload(ada), :accept, actor: {:user, user.id}, guests: 1)
    assert reload(ada).guest_names == ["Carol"]
    assert map_size(reload(ada).answers) == 3

    {:ok, _} = Events.reply(reload(ada), :decline)
    assert %{answers: nil, guest_names: nil} = reload(ada)
  end

  test "removing or remarking a question erases its answers", context do
    %{project: project, event: event} = context
    [meal, allergies, _help] = ids(event)
    ada = participant(project, event)
    {:ok, _} = accept(ada, form(event))

    rows = %{
      "0" => %{
        "id" => meal,
        "label" => "Dinner",
        "kind" => "choice",
        "options_text" => "Fish\nSoup"
      },
      "1" => %{
        "id" => allergies,
        "label" => "Allergies",
        "kind" => "text",
        "health_purpose" => ""
      }
    }

    {:ok, event} = Events.update_event(event, %{"questions" => rows}, :system)
    assert ids(event) == [meal, allergies]
    assert reload(ada).answers == %{meal => "Fish"}
  end

  test "health goes after seven days, the rest after the retention period", context do
    %{project: project, event: event} = context
    [_meal, allergies, _help] = ids(event)
    ada = participant(project, event)
    {:ok, _} = accept(ada, form(event))

    assert Answers.erase_expired(~U[2030-06-07 10:00:00Z]) == 0
    assert Answers.erase_expired(~U[2030-06-09 10:00:00Z]) == 1
    refute Map.has_key?(reload(ada).answers, allergies)
    assert reload(ada).guest_names

    assert Answers.erase_expired(~U[2030-10-01 10:00:00Z]) == 1
    assert %{answers: nil, guest_names: nil, state: :accepted} = reload(ada)
  end

  test "deleting the contact erases what the person wrote", %{project: project, event: event} do
    ada = participant(project, event)
    {:ok, _} = accept(ada, form(event))
    Repo.delete_all(from(c in Keila.Contacts.Contact, where: c.id == ^ada.contact_id))
    assert %{contact_id: nil, answers: nil, guest_names: nil} = reload(ada)
  end

  test "the participant list and its export hold the answers", context do
    %{project: project, event: event} = context
    {:ok, _} = accept(participant(project, event), form(event))

    [header, row] = Events.participants_table(event)
    assert Enum.take(header, -4) == ["guest_names", "Meal", "Allergies", "Help with setting up?"]
    assert Enum.take(row, -4) == ["Carol; Dan", "Fish", "Nuts", "yes"]
    assert [{_, [{"Fish", 1}]}, {_, [{"yes", 1}]}] = Answers.summary(event)
  end

  test "occurrences of a series ask the same questions", %{event: event} do
    soon = DateTime.utc_now() |> DateTime.add(7, :day) |> DateTime.truncate(:second)
    {:ok, event} = Events.update_event(event, %{"starts_at" => soon}, :system)

    {:ok, series} =
      Keila.Events.Recurring.create_series(event, %{
        "frequency" => "weekly",
        "horizon_days" => 30
      })

    [_source, next | _] = Keila.Events.Recurring.list_occurrences(series)
    assert ids(next) == ids(event)
    assert Enum.map(next.questions, & &1.label) == Enum.map(event.questions, & &1.label)
  end

  test "a duplicate asks the same questions", %{event: event} do
    {:ok, copy} = Events.duplicate_event(event)

    assert Enum.map(Events.get_event(copy.id).questions, & &1.label) ==
             Enum.map(event.questions, & &1.label)

    assert copy.ask_guest_names
  end

  test "registration keeps the answers until it is confirmed", context do
    %{conn: conn, event: event} = context
    path = Routes.public_registration_path(build_conn(), :new, event.public_key)
    page = conn |> get(path) |> html_response(200)
    assert page =~ "Please do not enter details about health" or page =~ "I explicitly consent"
    assert page =~ "/e/notice/"

    registration =
      Map.merge(form(event), %{
        "first_name" => "Ada",
        "last_name" => "Baker",
        "email" => "ada@example.org",
        "guest_count" => "1"
      })

    assert build_conn() |> post(path, %{"registration" => registration}) |> html_response(200)
    message = Repo.one!(from(m in Keila.Mailings.Message))
    refute message.text_body =~ "Nuts"
    [_, token] = Regex.run(~r{/e/confirm/([\w-]+)}, message.text_body)

    result = post(build_conn(), Routes.public_registration_path(build_conn(), :confirm, token))
    assert redirected_to(result) =~ "/e/r/"

    ada = Repo.one!(Participant)
    assert ada.guest_names == ["Carol"]
    assert map_size(ada.answers) == 3

    reply = get(result, redirected_to(result))
    page = html_response(reply, 200)
    assert page =~ "Nuts"
    assert page =~ "forget-health-form"
    [_, form_token] = Regex.run(~r/name="form" value="([^"]+)"/, page)

    after_delete =
      post(reply, Routes.public_event_path(build_conn(), :forget_health, event.id), %{
        "form" => form_token
      })

    assert html_response(after_delete, 200) =~ "has been deleted"
    assert %{state: :accepted, answers: answers} = reload(ada)
    assert map_size(answers) == 2
  end

  test "the notice for guests needs no personal link", %{conn: conn, event: event} do
    path = Routes.public_event_path(build_conn(), :notice, event.public_key)
    page = conn |> get(path) |> html_response(200)
    assert page =~ "If you are named as a guest"
    assert page =~ "7 days after the event"
  end

  test "nothing is asked without privacy details", %{conn: conn, project: project, event: event} do
    Repo.update_all(
      from(s in Keila.ProjectSettings.Settings, where: s.project_id == ^project.id),
      set: [data_controller: nil]
    )

    refute Answers.asked?(event)
    path = Routes.public_event_path(build_conn(), :notice, event.public_key)
    assert conn |> get(path) |> response(404)
  end

  test "the form of the organiser shows and saves the questions", context do
    %{conn: conn, project: project, event: event, user: user} = context
    conn = with_login(conn, user: user)

    page = conn |> get(Routes.event_path(conn, :edit, project.id, event.id)) |> html_response(200)
    assert page =~ "Allergies"
    assert page =~ "event[questions][4][label]"

    empty = %{"9" => %{"label" => ""}}

    result =
      put(conn, Routes.event_path(conn, :update, project.id, event.id), %{
        "event" => %{"questions" => empty}
      })

    assert redirected_to(result)
    assert Events.get_event(event.id).questions == []
  end

  defp rows(event, id, change) do
    event.questions
    |> Enum.with_index()
    |> Map.new(fn {q, i} ->
      row = %{
        "id" => q.id,
        "label" => q.label,
        "kind" => "#{q.kind}",
        "health_purpose" => "#{q.health_purpose}",
        "options_text" => Enum.join(q.options, "\n")
      }

      {"#{i}", if(q.id == id, do: Map.merge(row, change), else: row)}
    end)
  end

  test "a consent does not carry over to another purpose or wording", context do
    %{project: project, event: event} = context
    [_, allergies, _] = ids(event)
    ada = participant(project, event)
    {:ok, ada} = accept(ada, form(event))
    stale = form(event)

    for change <- [%{"health_purpose" => "access"}, %{"label" => "Illnesses?"}] do
      {:ok, updated} =
        Events.update_event(event, %{"questions" => rows(event, allergies, change)}, :system)

      refute Repo.get!(Participant, ada.id).answers[allergies]
      {:ok, ada} = accept(Repo.get!(Participant, ada.id), stale)
      refute ada.answers[allergies]
      assert Answers.revalidate(updated, %{allergies => %{"value" => "Nuts"}}) == nil
    end
  end

  test "removing with a record read before the reply still erases", context do
    %{project: project, event: event} = context
    ada = participant(project, event)
    {:ok, _} = accept(ada, form(event))
    {:ok, _} = Events.remove_participant(ada, :system)
    assert %{answers: nil, guest_names: nil} = Repo.get!(Participant, ada.id)
  end

  test "switching the guest names off erases them", %{project: project, event: event} do
    {:ok, ada} = accept(participant(project, event), form(event))
    assert ada.guest_names
    {:ok, _} = Events.update_event(event, %{"ask_guest_names" => "false"}, :system)
    assert Repo.get!(Participant, ada.id).guest_names == nil
  end

  test "long accents and null bytes are cut", %{event: event} do
    [meal, _, _] = ids(event)

    {:ok, event} =
      Events.update_event(
        event,
        %{"questions" => rows(event, meal, %{"kind" => "text"})},
        :system
      )

    long = "a\0" <> String.duplicate("\u0301", 10_000)
    %{^meal => stored} = Answers.clean(event, %{meal => long}, nil, nil)
    assert byte_size(stored) <= 2000
    refute stored =~ "\0"
  end

  test "a null byte in a name is a form error", %{conn: conn, event: event} do
    path = Routes.public_registration_path(conn, :create, event.public_key)

    params = %{
      "first_name" => "a\0b",
      "last_name" => "c\0d",
      "email" => "ada@example.org"
    }

    assert conn |> post(path, %{"registration" => params}) |> html_response(422)
  end
end
