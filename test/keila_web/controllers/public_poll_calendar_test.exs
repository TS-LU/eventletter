defmodule KeilaWeb.PublicPollCalendarTest do
  @moduledoc """
  Comparing a date poll with one's own calendar on the answer page (ADR 0038).
  The fetch is replaced, so that no server outside is needed.
  """
  # Changes the configuration, the environment and the log level of the instance
  use KeilaWeb.ConnCase, async: false
  import ExUnit.CaptureLog

  alias Keila.{Polls, ProjectSettings, Repo}
  alias Keila.Polls.CalendarCheck

  @secret "private-5b1c0e"
  @url "https://calendar.example.org/#{@secret}/basic.ics"

  setup do
    config = Application.get_env(:keila, CalendarCheck)
    level = Logger.level()
    demo = System.get_env("DEMO_MODE")

    on_exit(fn ->
      Application.put_env(:keila, CalendarCheck, config)
      Logger.configure(level: level)
      if demo, do: System.put_env("DEMO_MODE", demo), else: System.delete_env("DEMO_MODE")
    end)

    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))

    Keila.EventsTestHelper.privacy_ready!(project, %{
      "privacy_url" => "https://example.org/privacy"
    })

    context = poll!(project)
    stub(result(context.poll, [:busy, :free]))
    Map.put(context, :project, project)
  end

  # A running date poll with two dates and one invited person
  defp poll!(project, attrs \\ %{}) do
    starts_at =
      DateTime.utc_now() |> DateTime.add(7 * 86_400, :second) |> DateTime.truncate(:second)

    {:ok, poll} =
      Polls.create_poll(
        project.id,
        Map.merge(
          %{
            "title" => "Summer party",
            "time_zone" => "Europe/Luxembourg",
            "options" => [
              %{"starts_at" => starts_at},
              %{"starts_at" => DateTime.add(starts_at, 86_400, :second)}
            ]
          },
          attrs
        )
      )

    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    {:ok, poll} = Polls.open_poll(poll)
    poll = Polls.get_poll(poll.id)
    [p] = Polls.get_poll_participants(poll)
    %{poll: poll, p: p}
  end

  defp result(poll, states, empty? \\ false) do
    options = Enum.zip(Enum.map(poll.options, & &1.id), states) |> Map.new()
    {:ok, %{options: options, empty?: empty?}}
  end

  # The fetch runs in the request, so it can tell the test what it was asked for.
  defp stub(result) do
    test = self()

    configure(
      enabled: true,
      fetch: fn url, poll ->
        send(test, {:fetched, url, poll.id})
        result
      end
    )
  end

  defp configure(opts), do: Application.put_env(:keila, CalendarCheck, opts)

  # A conn with the session that the personal link opens
  defp open_link(conn, p) do
    get(conn, "/p/#{p.id}/#{p.link_version}/#{Polls.answer_link_hmac(p.id, p.link_version)}")
  end

  defp page(conn, poll), do: html_response(get(recycle(conn), "/p/r/#{poll.id}"), 200)

  defp form(p, poll),
    do:
      KeilaWeb.PublicLinks.form_token(
        Polls.get_participant(p.id),
        Polls.shown_options(Polls.get_poll(poll.id))
      )

  # What the browser sends with "Compare"
  defp compare(conn, %{poll: poll, p: p}, extra \\ %{}) do
    params = %{"form" => form(p, poll), "calendar_url" => @url, "calendar_consent" => "true"}
    post(recycle(conn), "/p/r/#{poll.id}/calendar", Map.merge(params, extra))
  end

  defp saved_nothing?(%{p: p}) do
    Repo.aggregate(Keila.Polls.Vote, :count) == 0 and
      is_nil(Polls.get_participant(p.id).answered_at)
  end

  defp option_id(poll, index), do: to_string(Enum.at(poll.options, index).id)

  defp checked?(body, poll, index, value) do
    name = Regex.escape(~s(name="answers[#{option_id(poll, index)}]"))

    body
    |> String.split("<input")
    |> Enum.any?(fn tag ->
      [tag | _] = String.split(tag, ">")
      tag =~ Regex.compile!(name) and tag =~ ~s(value="#{value}") and tag =~ ~r/\schecked\b/
    end)
  end

  defp input(body, id_or_name) do
    body
    |> String.split("<input")
    |> Enum.map(&(&1 |> String.split(">") |> hd()))
    |> Enum.find(&(&1 =~ id_or_name))
  end

  describe "the box" do
    test "is on the answer page with the notice and an empty consent", %{
      conn: conn,
      poll: poll,
      p: p
    } do
      body = conn |> open_link(p) |> page(poll)

      assert body =~ "Compare with my calendar"
      assert body =~ "We fetch your calendar once"
      assert body =~ "I expressly consent that Example Club fetches"
      assert body =~ "Only use a work calendar if your employer allows it."
      assert body =~ "for 15 minutes"
      assert body =~ "1 Main Street, Example Town"
      assert body =~ "Example Data Protection Authority"
      assert body =~ ~s(href="https://example.org/privacy")
      assert body =~ ~s(src="/js/calendar-check.js")

      consent = input(body, ~s(name="calendar_consent"))
      refute consent =~ ~r/\schecked\b/
      # No value: the address never comes back into the page
      refute input(body, ~s(name="calendar_url")) =~ "value="

      # Inside the form of the answers, and before its other buttons
      [_, form] = String.split(body, ~s(id="poll-date-form"), parts: 2)
      [before_save | _] = String.split(form, "Save answers", parts: 2)

      assert [_, _] =
               String.split(before_save, ~s(formaction="/p/r/#{poll.id}/calendar#kalender"))

      assert [first | _] = Regex.scan(~r/<button[^>]*type="submit"[^>]*>/, form)
      assert hd(first) =~ "formaction="
      refute_received {:fetched, _, _}
    end

    test "is missing while the instance has it switched off", context do
      configure(enabled: false)
      assert_not_offered(context)
    end

    test "is missing without complete privacy details", %{project: project} = context do
      {:ok, _} = ProjectSettings.update(project.id, %{"data_controller" => ""})
      assert_not_offered(context)
    end

    test "is missing without a privacy policy", %{project: project} = context do
      {:ok, _} = ProjectSettings.update(project.id, %{"privacy_url" => ""})
      assert_not_offered(context)
    end

    test "is only for date polls", %{conn: conn, project: project} do
      {:ok, poll} =
        Polls.create_poll(project.id, %{
          "title" => "Lunch",
          "kind" => "choice",
          "options" => [%{"label" => "Soup"}, %{"label" => "Salad"}]
        })

      contact = insert!(:contact, project_id: project.id)
      {:ok, 1} = Polls.add_participants(poll, [contact.id])
      {:ok, poll} = Polls.open_poll(poll)
      poll = Polls.get_poll(poll.id)
      [p] = Polls.get_poll_participants(poll)

      assert_not_offered(%{conn: conn, poll: poll, p: p})
    end

    test "is gone once the poll is closed", %{conn: conn, poll: poll, p: p} = context do
      conn = open_link(conn, p)
      token = form(p, poll)
      {:ok, _} = Polls.close_poll(poll)

      body = page(conn, poll)
      refute body =~ "calendar_url"

      conn = compare(conn, context, %{"form" => token})
      refute html_response(conn, 200) =~ "calendar_url"
      refute_received {:fetched, _, _}
    end

    test "is offered in an anonymous poll, and comparing saves nothing there", %{
      conn: conn,
      project: project
    } do
      context = poll!(project, %{"anonymous" => true})
      stub(result(context.poll, [:busy, :free]))
      conn = open_link(conn, context.p)
      assert page(conn, context.poll) =~ "Compare with my calendar"

      assert html_response(compare(conn, context), 200) =~ "Busy in your calendar"
      assert saved_nothing?(context)
    end
  end

  # Neither on the page nor for a direct request
  defp assert_not_offered(%{conn: conn, poll: poll, p: p} = context) do
    conn = open_link(conn, p)
    body = page(conn, poll)
    refute body =~ "calendar_url"
    refute body =~ "calendar-check.js"

    assert compare(conn, context).status == 404
    refute_received {:fetched, _, _}
  end

  describe "comparing" do
    test "shows a note at each date and keeps what is chosen", %{project: project} = context do
      context = Map.merge(context, poll!(project, %{"allow_remarks" => true}))
      %{poll: poll, p: p} = context
      stub(result(poll, [:busy, :free]))
      conn = open_link(context.conn, p)

      conn =
        compare(conn, context, %{
          "answers" => %{option_id(poll, 1) => "maybe"},
          "remark" => "Only after eight"
        })

      body = html_response(conn, 200)
      poll_id = poll.id
      assert_received {:fetched, @url, ^poll_id}

      assert body =~ "Compared. The note is next to each date."
      assert body =~ ~s(data-calendar="busy")
      assert body =~ ~s(data-calendar="free")
      assert body =~ "Busy in your calendar"
      assert body =~ "Free in your calendar"
      assert body =~ "Compare again"
      assert checked?(body, poll, 1, "maybe")
      refute checked?(body, poll, 0, "yes")
      assert body =~ "Only after eight"
      refute input(body, ~s(name="calendar_consent")) =~ ~r/\schecked\b/
      assert saved_nothing?(context)
    end

    test "leads to the answer page when its address is opened again", %{poll: poll} = context do
      conn = context.conn |> open_link(context.p) |> compare(context)
      assert_received {:fetched, _, _}

      conn = get(recycle(conn), "/p/r/#{poll.id}/calendar")
      assert redirected_to(conn) == "/p/r/#{poll.id}"
      assert conn |> recycle() |> page(poll) =~ "Compare with my calendar"
      refute_received {:fetched, _, _}
    end

    test "fetches nothing without the consent", %{p: p} = context do
      conn = open_link(context.conn, p)

      for consent <- [nil, "false", "on", ""] do
        conn = compare(conn, context, %{"calendar_consent" => consent})
        body = html_response(conn, 422)
        assert body =~ "Tick the consent first."
        assert body =~ "For security reasons the field is empty again."
      end

      conn =
        post(recycle(conn), "/p/r/#{context.poll.id}/calendar", %{
          "form" => form(p, context.poll),
          "calendar_url" => @url
        })

      assert html_response(conn, 422) =~ "Tick the consent first."
      refute_received {:fetched, _, _}
    end

    test "says what to do with an empty field", %{p: p} = context do
      conn = open_link(context.conn, p)
      conn = compare(conn, context, %{"calendar_url" => "  "})

      assert html_response(conn, 200) =~
               "To compare, paste the address. To save, choose “Save answers” below."

      refute_received {:fetched, _, _}
      assert saved_nothing?(context)
    end

    test "says why a calendar was not compared", %{project: project, conn: conn} do
      for {reason, status, text} <- [
            {:bad_address, 422, "This is not a subscription address."},
            {:not_found, 422, "There is no shared calendar at this address."},
            {:not_a_calendar, 422, "There is no calendar at this address."},
            {:too_large, 422, "The calendar is too large."},
            {:unreachable, 422, "The calendar could not be fetched."},
            {:busy, 429, "Please try again in a few minutes."}
          ] do
        context = poll!(project)
        stub({:error, reason})
        body = conn |> open_link(context.p) |> compare(context) |> html_response(status)

        assert body =~ text
        assert body =~ ~s(role="alert")
        assert body =~ "For security reasons the field is empty again."
        refute body =~ "data-calendar="
      end
    end

    test "says when the calendar has nothing on these days", context do
      stub(result(context.poll, [:free, :free], true))
      body = context.conn |> open_link(context.p) |> compare(context) |> html_response(200)
      assert body =~ "The calendar has nothing on these days. Is it the right one?"
    end

    test "explains whole-day entries", context do
      stub(result(context.poll, [:all_day, :day_entry]))
      body = context.conn |> open_link(context.p) |> compare(context) |> html_response(200)
      assert body =~ "All-day entry in your calendar"
      assert body =~ "Entry on this day"
      assert body =~ "Whole-day entries can be a holiday or just a birthday."
    end

    test "says when no date could be compared", context do
      stub(result(context.poll, [:unknown, :unknown]))
      body = context.conn |> open_link(context.p) |> compare(context) |> html_response(200)
      assert body =~ "The calendar could be read, but not compared with any date."
      assert body =~ "Could not be compared for this date"
    end

    test "is in the language of the poll", %{project: project, conn: conn} do
      for {language, texts} <- [
            {"de", ["Noch einmal vergleichen", "Laut Kalender belegt"]},
            {"fr", ["Comparer à nouveau", "Occupé selon l’agenda"]},
            {"lb", ["Nach eng Kéier vergläichen", "Laut Kalenner besat"]}
          ] do
        context = poll!(project, %{"language" => language})
        stub(result(context.poll, [:busy, :free]))
        body = conn |> open_link(context.p) |> compare(context) |> html_response(200)
        for text <- texts, do: assert(body =~ text)
      end
    end

    test "goes through the safe fetch when nothing replaces it", context do
      configure(enabled: true)
      conn = open_link(context.conn, context.p)
      conn = compare(conn, context, %{"calendar_url" => "https://localhost/basic.ics"})
      assert html_response(conn, 422) =~ "This is not a subscription address."
    end

    test "fetches nothing when the dates have changed", %{poll: poll, p: p} = context do
      conn = open_link(context.conn, p)
      token = form(p, poll)
      [first | _] = poll.options

      Repo.update!(
        Ecto.Changeset.change(first, starts_at: DateTime.add(first.starts_at, 3600, :second))
      )

      conn = compare(conn, context, %{"form" => token})
      assert html_response(conn, 409) =~ "Nothing was saved."
      refute_received {:fetched, _, _}
    end

    test "fetches nothing for the form of another person or without one", context do
      %{poll: poll, p: p, project: project} = context
      other = poll!(project)
      conn = open_link(context.conn, p)

      for token <- [form(other.p, other.poll), "made-up", nil] do
        assert compare(conn, context, %{"form" => token}).status == 409
      end

      # Without the session of the personal link
      conn =
        post(build_conn(), "/p/r/#{poll.id}/calendar", %{
          "form" => form(p, poll),
          "calendar_url" => @url,
          "calendar_consent" => "true"
        })

      assert conn.status == 404
      refute_received {:fetched, _, _}
    end

    test "is locked in the demo", %{p: p} = context do
      System.put_env("DEMO_MODE", "true")
      conn = open_link(context.conn, p)

      body = page(conn, context.poll)
      assert body =~ "Compare with my calendar"
      assert input(body, ~s(name="calendar_url")) =~ "disabled"
      assert input(body, ~s(name="calendar_consent")) =~ "disabled"

      assert compare(conn, context).status == 403
      refute_received {:fetched, _, _}
    end

    test "is limited per network behind a trusted proxy", %{poll: poll, p: p} = context do
      brake = Application.get_env(:keila, KeilaWeb.LoginBrake, [])
      Application.put_env(:keila, KeilaWeb.LoginBrake, trusted_proxies: ["127.0.0.1"])
      on_exit(fn -> Application.put_env(:keila, KeilaWeb.LoginBrake, brake) end)
      test = self()
      {:ok, result} = result(poll, [:busy, :free])

      configure(
        enabled: true,
        fetch: fn _url, _poll ->
          running = :sys.get_state(Keila.Polls.CalendarLimit).running
          send(test, {:running, Map.values(running)})
          {:ok, result}
        end
      )

      conn =
        context.conn
        |> open_link(p)
        |> recycle()
        |> put_req_header("x-forwarded-for", "203.0.113.7")
        |> post("/p/r/#{poll.id}/calendar", %{
          "form" => form(p, poll),
          "calendar_url" => @url,
          "calendar_consent" => "true"
        })

      assert conn.status == 200
      assert_received {:running, running}
      assert [{:person, p.id}, {:network, "203.0.113.7"}] in running
    end

    test "is limited per person, and saving still works", %{poll: poll, p: p} = context do
      conn = open_link(context.conn, p)

      for _ <- 1..5 do
        assert compare(conn, context).status == 200
        assert_received {:fetched, _, _}
      end

      assert html_response(compare(conn, context), 429) =~ "Please try again in a few minutes."
      refute_received {:fetched, _, _}

      conn =
        post(recycle(conn), "/p/r/#{poll.id}", %{
          "form" => form(p, poll),
          "answers" => %{option_id(poll, 0) => "yes"}
        })

      assert html_response(conn, 200) =~ "Your answers have been saved."
    end
  end

  describe "the address" do
    test "is not fetched when the answers are saved", %{poll: poll, p: p} = context do
      conn = open_link(context.conn, p)

      conn =
        post(recycle(conn), "/p/r/#{poll.id}", %{
          "form" => form(p, poll),
          "answers" => %{option_id(poll, 0) => "yes"},
          "calendar_url" => @url,
          "calendar_consent" => "true"
        })

      body = html_response(conn, 200)
      assert body =~ "Your answers have been saved. The calendar was not compared."
      refute body =~ @secret
      refute_received {:fetched, _, _}
      assert Polls.get_participant(p.id).answered_at
    end

    test "appears in no page, cookie or log", %{poll: poll, p: p} = context do
      conn = open_link(context.conn, p)

      log =
        capture_log(fn ->
          Logger.configure(level: :debug)

          for result <- [result(poll, [:busy, :free]), {:error, :unreachable}] do
            stub(result)
            conn = compare(conn, context)
            assert_received {:fetched, @url, _}
            refute conn.resp_body =~ @secret
            refute inspect(conn.resp_cookies) =~ @secret
            refute inspect(Plug.Conn.get_session(conn)) =~ @secret
            refute inspect(conn.params) =~ @secret
            refute inspect(conn.body_params) =~ @secret
          end

          conn = compare(conn, context, %{"calendar_consent" => nil})
          refute conn.resp_body =~ @secret

          conn =
            post(recycle(conn), "/p/r/#{poll.id}", %{
              "form" => form(p, poll),
              "answers" => %{option_id(poll, 0) => "yes"},
              "calendar_url" => @url
            })

          refute conn.resp_body =~ @secret
          Logger.configure(level: :warning)
        end)

      # The capture works and has the database queries and the request
      assert log =~ "QUERY OK"
      assert log =~ "POST /p/r/#{poll.id}"
      refute log =~ @secret

      # Error reports and request logs filter the parameter by its name
      assert Phoenix.Logger.filter_values(%{"calendar_url" => @url}) ==
               %{"calendar_url" => "[FILTERED]"}
    end
  end
end
