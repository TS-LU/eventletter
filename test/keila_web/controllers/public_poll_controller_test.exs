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

  defp form(p, poll),
    do:
      KeilaWeb.PublicLinks.form_token(
        Polls.get_participant(p.id),
        Polls.shown_options(Polls.get_poll(poll.id))
      )

  defp option_ids(poll), do: Enum.map(poll.options, &to_string(&1.id))

  test "the answer page uses the theme of the poll project", %{conn: conn, poll: poll, p1: p} do
    {:ok, _} =
      Keila.Themes.update_project_settings(poll.project_id, %{"accent_color" => "#3366cc"})

    conn = get(conn, link_path(p))
    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
    assert body =~ "--accent-500: 51 102 204"
  end

  test "the page names the time zone and lets long answers stack", %{
    conn: conn,
    poll: poll,
    p1: p
  } do
    conn = get(conn, link_path(p))
    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
    assert body =~ ~r/All times are local time in Luxembourg \(UTC\+[12]( \/ UTC\+2)?\)\./
    assert body =~ "grid-cols-1 sm:grid-cols-3"
  end

  test "the invitation email names the time zone", %{poll: poll, p1: p} do
    content = Keila.Polls.Emails.build(:invitation, poll, Polls.get_participant(p.id))
    assert content.text_body =~ "All times are local time in Luxembourg (UTC+"
    assert content.html_body =~ "All times are local time in Luxembourg (UTC+"
  end

  test "the answer page links the online meeting", %{conn: conn, poll: poll, p1: p} do
    url = "https://meet.example.org/party"
    Keila.Repo.update!(Ecto.Changeset.change(poll, online_meeting_url: url))

    conn = get(conn, link_path(p))
    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
    assert body =~ ~s(href="#{url}" rel="noreferrer noopener")
    assert body =~ "Open the meeting"
  end

  test "the answer page drops the link once the fixed date is over", %{
    conn: conn,
    poll: poll,
    p1: p
  } do
    url = "https://meet.example.org/party"
    Keila.Repo.update!(Ecto.Changeset.change(poll, online_meeting_url: url))
    [option | _] = poll.options
    {:ok, _} = Polls.close_poll(Polls.get_poll(poll.id), option.id)
    conn = get(conn, link_path(p))
    page = fn -> html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200) end
    hours_ago = &(DateTime.utc_now() |> DateTime.add(-&1 * 3600) |> DateTime.truncate(:second))

    move = fn starts_at, ends_at ->
      Keila.Polls.Option
      |> Keila.Repo.get!(option.id)
      |> Ecto.Changeset.change(starts_at: starts_at, ends_at: ends_at)
      |> Keila.Repo.update!()
    end

    move.(hours_ago.(72), hours_ago.(1))
    assert page.() =~ url

    move.(hours_ago.(72), hours_ago.(3))
    refute page.() =~ url

    # Without an end the date lasts until the end of its day.
    move.(hours_ago.(0), nil)
    assert page.() =~ url

    move.(hours_ago.(72), nil)
    refute page.() =~ url
  end

  test "the answer page of an archived poll has no meeting link", %{
    conn: conn,
    poll: poll,
    p1: p
  } do
    url = "https://meet.example.org/party"
    conn = get(conn, link_path(p))
    Keila.Repo.update!(Ecto.Changeset.change(poll, online_meeting_url: url, state: :archived))

    refute get(recycle(conn), "/p/r/#{poll.id}").resp_body =~ url
  end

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

    conn =
      post(recycle(conn), "/p/r/#{poll.id}", %{
        "form" => form(p1, poll),
        "answers" => %{a => "yes", b => "no"}
      })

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

    conn =
      post(recycle(conn), "/p/r/#{poll.id}", %{
        "form" => form(p1, poll),
        "answers" => %{a => "maybe"}
      })

    body = html_response(conn, 200)
    assert body =~ "Ben Test"
    assert body =~ "Anna Test"
  end

  test "dates without a choice are saved as no", %{conn: conn, poll: poll, p1: p} do
    [a, b] = option_ids(poll)
    conn = get(conn, link_path(p))

    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
    # The first number is counted by CSS while the person chooses
    assert body
           |> Floki.parse_document!()
           |> Floki.find("[data-test=poll-progress]")
           |> Floki.text() =~
             ~r/^\s*of 2 dates answered\s*$/

    assert body =~ "Dates without an answer are saved as “No”."
    assert body =~ ~s|aria-describedby="poll-progress-hints"|
    refute body =~ "poll-progress-again"
    assert body =~ ~s(class="peer sr-only")

    conn =
      post(recycle(conn), "/p/r/#{poll.id}", %{
        "form" => form(p, poll),
        "answers" => %{a => "maybe"}
      })

    body = html_response(conn, 200)
    assert Polls.answers_of(p) == %{a => :maybe, b => :no}

    assert body =~ "Your answers"
    assert body =~ "You can change your answers on this page as long as the poll is open."
  end

  test "the progress keeps the order of the words in every language", %{poll: poll} do
    for {locale, before, rest} <- [
          {"de", "", " von 8 beantwortet"},
          {"fr", "", " sur 8 avec réponse"},
          {"en", "", " of 8 dates answered"}
        ] do
      Gettext.with_locale(KeilaWeb.Gettext.Backend, locale, fn ->
        assert KeilaWeb.PublicPollView.progress_parts(8) == {before, rest}
      end)
    end

    assert length(poll.options) == 2
  end

  test "a closed poll shows no progress; the best date is named for screen readers", %{
    conn: conn,
    poll: poll,
    p1: p
  } do
    [a, _b] = option_ids(poll)
    {:ok, _} = Polls.answer_all(p, %{a => "yes"})
    {:ok, _} = Polls.close_poll(poll)
    conn = get(conn, link_path(p))
    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
    refute body =~ "poll-progress"

    legends = body |> Floki.parse_document!() |> Floki.find("legend") |> Enum.map(&Floki.text/1)
    assert [best, other] = legends
    assert best =~ "Best date so far"
    refute other =~ "Best date so far"
  end

  test "the summary names the answer deadline", %{conn: conn, poll: poll, p1: p} do
    closes_at = DateTime.utc_now() |> DateTime.add(3 * 86_400, :second)
    {:ok, poll} = Polls.update_poll(poll, %{"closes_at" => closes_at})
    [a, b] = option_ids(poll)

    conn = get(conn, link_path(p))

    conn =
      post(recycle(conn), "/p/r/#{poll.id}", %{
        "form" => form(p, poll),
        "answers" => %{a => "yes", b => "no"}
      })

    body = html_response(conn, 200)

    assert body =~
             "You can change your answers on this page until " <>
               Keila.Events.Emails.format_datetime(poll.closes_at, poll.time_zone)
  end

  test "dates are grouped by month", %{conn: conn, poll: poll, p1: p} do
    conn = get(conn, link_path(p))
    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)

    first = hd(poll.options).starts_at |> DateTime.shift_zone!(poll.time_zone)
    month = Calendar.strftime(first, "%B %Y")
    assert body =~ month
    assert body =~ Calendar.strftime(first, "%d.%m.%Y")
    assert body =~ "Please do not forward the link."
    refute body =~ "can answer on behalf of"
  end

  test "the grid shows the own row first and the totals", %{
    conn: conn,
    poll: poll,
    p1: p1,
    p2: p2
  } do
    [a, b] = option_ids(poll)
    {:ok, poll} = Polls.update_poll(poll, %{"show_names" => true})
    {:ok, _} = Polls.answer(p2, %{a => "yes", b => "maybe"})

    conn = get(conn, link_path(p1))

    conn =
      post(recycle(conn), "/p/r/#{poll.id}", %{
        "form" => form(p1, poll),
        "answers" => %{a => "yes", b => "no"}
      })

    body = html_response(conn, 200)

    [_, grid] = String.split(body, ~s(id="poll-grid"), parts: 2)
    assert grid =~ ~r/Anna Test\s*<span class="text-gray-600">\(you\)/
    {anna, _} = :binary.match(grid, "Anna Test")
    {ben, _} = :binary.match(grid, "Ben Test")
    assert anna < ben
    assert grid =~ "Total"
    assert grid =~ "✓ 2 · ~ 0"
    assert body =~ "Show names"
    assert body =~ "Best date so far"
  end

  test "private answers cannot be shared afterwards", %{poll: poll, p1: person} do
    {:ok, poll} = Polls.update_poll(poll, %{"allow_remarks" => true})
    [first | _] = option_ids(poll)
    {:ok, _} = Polls.answer_all(person, %{first => "yes"}, remark: "private")

    assert {:error, :answers_private} = Polls.update_poll(poll, %{"show_names" => true})
    refute Polls.get_poll(poll.id).show_names
  end

  test "a form shown before sharing was enabled must be reviewed", %{poll: poll, p1: person} do
    shown = Polls.shown_options(poll)
    {:ok, _} = Polls.update_poll(poll, %{"show_names" => true})
    assert {:error, :options_changed} = Polls.answer_all(person, %{}, shown: shown)
    refute Polls.get_participant(person.id).answered_at
  end

  test "remarks when the poll allows them", %{conn: conn, poll: poll, p1: p1, p2: p2} do
    [a, _b] = option_ids(poll)
    conn = get(conn, link_path(p1))
    refute html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200) =~ ~s(name="remark")

    {:ok, poll} = Polls.update_poll(poll, %{"allow_remarks" => true, "show_names" => true})
    body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
    assert body =~ ~s(name="remark")
    assert body =~ "The organisers and the other participants see it."

    {:ok, _} = Polls.answer_all(p2, %{a => "yes"}, remark: "bringing cake")

    conn =
      post(recycle(conn), "/p/r/#{poll.id}", %{
        "form" => form(p1, poll),
        "answers" => %{a => "yes"},
        "remark" => "late"
      })

    body = html_response(conn, 200)
    assert Polls.get_participant(p1.id).remark == "late"
    assert body =~ "Your remark:"
    assert body =~ "“bringing cake”"
  end

  test "invalid answers and closed polls", %{conn: conn, poll: poll, p1: p} do
    [a, _] = option_ids(poll)
    conn = get(conn, link_path(p))

    conn2 =
      post(recycle(conn), "/p/r/#{poll.id}", %{
        "form" => form(p, poll),
        "answers" => %{a => "perhaps"}
      })

    assert html_response(conn2, 422) =~ "could not be saved"

    {:ok, _} = Polls.close_poll(poll, a)

    conn3 =
      post(recycle(conn), "/p/r/#{poll.id}", %{
        "form" => form(p, poll),
        "answers" => %{a => "yes"}
      })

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

  describe "security review" do
    test "a form shown for one person cannot change another person's answers", %{
      conn: conn,
      poll: poll,
      p1: p1,
      p2: p2
    } do
      [a, _b] = option_ids(poll)
      conn = get(conn, link_path(p1))
      body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
      [_, form_p1] = Regex.run(~r/name="form" value="([^"]+)"/, body)

      conn = get(recycle(conn), link_path(p2))

      conn =
        post(recycle(conn), "/p/r/#{poll.id}", %{"form" => form_p1, "answers" => %{a => "yes"}})

      assert html_response(conn, 409) =~ "opened for another invitation"
      assert is_nil(Polls.get_participant(p1.id).answered_at)
      assert is_nil(Polls.get_participant(p2.id).answered_at)
    end

    test "a date added after the page was loaded is not saved as no", %{
      conn: conn,
      poll: poll,
      p1: p1
    } do
      [a, b] = option_ids(poll)
      first = Enum.find(poll.options, &(to_string(&1.id) == a))
      # The form was rendered when the poll had only the first date.
      form = KeilaWeb.PublicLinks.form_token(p1, [[a, Polls.option_fingerprint(first)]])

      conn = get(conn, link_path(p1))
      conn = post(recycle(conn), "/p/r/#{poll.id}", %{"form" => form, "answers" => %{a => "yes"}})
      assert html_response(conn, 200)

      answers = Polls.answers_of(Polls.get_participant(p1.id))
      assert answers[a] == :yes
      refute Map.has_key?(answers, b)

      # Answers for a date the form did not show are refused.
      conn =
        post(recycle(conn), "/p/r/#{poll.id}", %{"form" => form, "answers" => %{b => "yes"}})

      assert html_response(conn, 409) =~ "dates of this poll have changed"
    end

    test "answers are not saved when the time of a shown date changed", %{
      conn: conn,
      poll: poll,
      p1: p1
    } do
      [a, _b] = option_ids(poll)
      form = form(p1, poll)

      first = Enum.find(poll.options, &(to_string(&1.id) == a))

      first
      |> Ecto.Changeset.change(starts_at: DateTime.add(first.starts_at, 3600, :second))
      |> Keila.Repo.update!()

      conn = get(conn, link_path(p1))
      conn = post(recycle(conn), "/p/r/#{poll.id}", %{"form" => form, "answers" => %{a => "yes"}})
      assert html_response(conn, 409) =~ "dates of this poll have changed"
      assert is_nil(Polls.get_participant(p1.id).answered_at)
    end

    test "the link stops working when the contact is deleted", %{
      conn: conn,
      poll: poll,
      p1: p1
    } do
      conn = get(conn, link_path(p1))
      assert html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)

      :ok = Keila.Contacts.delete_contact(p1.contact_id)
      assert Polls.get_participant(p1.id).link_version == p1.link_version + 1

      assert html_response(get(recycle(conn), "/p/r/#{poll.id}"), 404)
      assert html_response(get(build_conn(), link_path(p1)), 404)
    end
  end

  describe "without \"if need be\"" do
    setup %{poll: poll} do
      {:ok, _} = Polls.update_poll(poll, %{"allow_maybe" => false, "allow_remarks" => true})
      %{poll: Polls.get_poll(poll.id)}
    end

    test "people choose between yes and no", %{conn: conn, poll: poll, p1: p} do
      conn = get(conn, link_path(p))
      body = html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)
      assert body =~ ~s|value="yes"|
      assert body =~ ~s|value="no"|
      refute body =~ ~s|value="maybe"|
      refute body =~ "If need be"

      [a, _] = option_ids(poll)

      conn =
        post(recycle(conn), "/p/r/#{poll.id}", %{
          "form" => form(p, poll),
          "answers" => %{a => "yes"}
        })

      body = html_response(conn, 200)
      assert body =~ "Yes: 1 · No: 0"
      refute body =~ "If need be"
    end

    test "an answer from an earlier page keeps the other choices", %{
      conn: conn,
      poll: poll,
      p1: p
    } do
      conn = get(conn, link_path(p))
      [a, b] = option_ids(poll)

      params = %{
        "form" => form(p, poll),
        "answers" => %{a => "yes", b => "maybe"},
        "remark" => "only after 8 pm"
      }

      body = conn |> recycle() |> post("/p/r/#{poll.id}", params) |> html_response(422)
      assert Polls.answers_of(p) == %{}

      assert body =~ "“If need be” is no longer available in this poll. Nothing was saved yet."
      assert body =~ "only after 8 pm"

      page = Floki.parse_document!(body)
      assert [_] = Floki.find(page, ~s|input[name="answers[#{a}]"][value="yes"][checked]|)
      assert [] = Floki.find(page, ~s|input[name="answers[#{b}]"][checked]|)
      assert Floki.text(Floki.find(page, "#poll-date-#{b}-again")) =~ "Please choose again."
      assert [] = Floki.find(page, "#poll-date-#{a}-again")

      assert [_, _] =
               Floki.find(page, ~s|input[aria-describedby="poll-date-#{b}-again"]|)

      # Without a new choice the browser holds the form back; otherwise the
      # date would be saved as a "no".
      assert [_, _] = Floki.find(page, ~s|input[name="answers[#{b}]"][required]|)
      assert [] = Floki.find(page, ~s|input[name="answers[#{a}]"][required]|)

      assert page |> Floki.find("#poll-progress-hints #poll-progress-again") |> Floki.text() =~
               "Please choose again for the marked dates."

      # The date counts as answered only once it has a new choice.
      assert page |> Floki.find("#poll-date-#{b}") |> Floki.attribute("class") |> hd() =~
               "has-[:checked]:[counter-increment:answered]"

      malformed = %{params | "remark" => %{"x" => "1"}}
      assert conn |> recycle() |> post("/p/r/#{poll.id}", malformed) |> html_response(422)
    end
  end
end
