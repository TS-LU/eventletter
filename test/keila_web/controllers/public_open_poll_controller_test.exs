defmodule KeilaWeb.PublicOpenPollControllerTest do
  @moduledoc "The public page of open date polls and the page of a person's own answer."
  # Changes the configuration and the log level of the whole instance
  use KeilaWeb.ConnCase, async: false
  import ExUnit.CaptureLog
  import Ecto.Query
  import Keila.OpenPollsTestHelper
  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias Keila.{Polls, ProjectSettings, Repo}
  alias Keila.Polls.{Open, OpenResponse}
  alias KeilaWeb.OpenPollAccess

  @cookie "_eventletter_answer"

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, %{"name" => "Club"})
    open_polls_ready!(project)

    # More requests from one address than people make
    put_env(KeilaWeb.LoginBrake, trusted_proxies: [])
    %{project: project, user: user}
  end

  defp put_env(key, value) do
    old = Application.get_env(:keila, key)
    Application.put_env(:keila, key, value)

    on_exit(fn ->
      if old,
        do: Application.put_env(:keila, key, old),
        else: Application.delete_env(:keila, key)
    end)
  end

  defp path(poll), do: "/o/p/" <> Open.settings(poll).public_key

  defp token(html) do
    [_, token] = Regex.run(~r/name="form" value="([^"]+)"/, html)
    token
  end

  defp form(poll), do: build_conn() |> get(path(poll)) |> html_response(200) |> token()

  defp fields(poll, attrs) do
    [first | _] = poll.options
    Map.merge(%{"name" => "A. B.", "answers" => %{to_string(first.id) => "yes"}}, attrs)
  end

  defp send_form(poll, token, attrs \\ %{}),
    do: post(build_conn(), path(poll), poll |> fields(attrs) |> Map.put("form", token))

  defp responses(poll), do: Repo.all(from(r in OpenResponse, where: r.poll_id == ^poll.id))

  defp link_path(html_or_response)
  defp link_path(%OpenResponse{} = r), do: URI.parse(Open.answer_url(r)).path

  defp link_path(html) do
    [_, url] = Regex.run(~r/id="open-poll-link" value="([^"]+)"/, html)
    URI.parse(url).path
  end

  # The browser of a person who has opened the personal link
  defp open_link(response), do: build_conn() |> get(link_path(response)) |> recycle()

  defp text(html),
    do: html |> Floki.parse_document!() |> Floki.text() |> String.split() |> Enum.join(" ")

  describe "the poll" do
    test "shows the dates, the notice and no other cookie", %{project: project} do
      poll =
        open_poll!(project, %{
          "location" => "Club house",
          "online_meeting_url" => "https://meet.example.org/secret-room"
        })

      conn = get(build_conn(), path(poll))
      html = html_response(conn, 200)

      assert html =~ "<title>Next hike – date poll"
      assert html =~ "Club house"
      assert html =~ "The meeting takes place online."
      refute html =~ "secret-room"
      assert html =~ "[PLACEHOLDER: first level, 30 days]"
      assert html =~ "[PLACEHOLDER: right to object]"
      refute html =~ "[PLACEHOLDER: counts]"
      for option <- poll.options, do: assert(html =~ "answers[#{option.id}]")

      assert get_resp_header(conn, "set-cookie") == []
      assert get_resp_header(conn, "x-robots-tag") == ["noindex, nofollow"]
      assert get_resp_header(conn, "referrer-policy") == ["no-referrer"]
      assert get_resp_header(conn, "cache-control") == ["no-store"]
      assert html_response(get(build_conn(), path(poll) <> "/privacy"), 200) =~ "second level"
    end

    test "loads nothing from other addresses", %{project: project} do
      poll = open_poll!(project)
      response = respond!(poll)

      pages = [
        build_conn() |> get(path(poll)) |> html_response(200),
        response |> open_link() |> get("/o/answer") |> html_response(200),
        response |> open_link() |> get("/o/answer/edit") |> html_response(200)
      ]

      for html <- pages do
        document = Floki.parse_document!(html)

        for {tag, attribute} <- [{"script", "src"}, {"link", "href"}, {"img", "src"}],
            address <- Floki.attribute(document, tag, attribute),
            do: assert(address =~ ~r{\A/(?!/)} or address =~ ~r{\Adata:})

        refute html =~ "@import"
      end
    end

    test "does not exist for a draft, also not for its organiser", %{project: project, user: user} do
      poll = date_poll!(project, %{"closes_at" => in_days(5)})
      {:ok, settings} = Open.make_open(poll)
      conn = with_login(build_conn(), user: user)

      assert html_response(get(conn, "/o/p/" <> settings.public_key), 404) =~ "not valid"
    end

    test "answers 404 for unknown and replaced links and when switched off", %{project: project} do
      poll = open_poll!(project)
      old = path(poll)
      {:ok, _} = Open.renew_public_key(poll)

      for path <- [old, "/o/p/x", "/o/p/%00", old <> "/privacy"],
          do: assert(html_response(get(build_conn(), path), 404) =~ "This link is not valid.")

      response = respond!(poll)
      put_env(Keila.Polls.Open, enabled: false)

      for path <- [path(poll), link_path(response), "/o/answer"],
          do: assert(html_response(get(build_conn(), path), 404) =~ "This link is not valid.")
    end

    test "closes when a condition fails later, reading and deleting go on", %{project: project} do
      poll = open_poll!(project)
      response = respond!(poll)
      form = form(poll)

      {:ok, _} = ProjectSettings.update(project.id, %{"privacy_url" => ""})

      html = html_response(get(build_conn(), path(poll)), 200)
      assert html =~ "This poll is not available at the moment."
      refute html =~ poll.title

      assert html_response(send_form(poll, form), 409) =~ "not available"
      assert [_] = responses(poll)

      browser = open_link(response)
      html = html_response(get(browser, "/o/answer"), 200)
      assert html =~ "You cannot change your answer, but you can delete it."
      refute html =~ "/o/answer/edit"

      form = browser |> get("/o/answer/delete") |> html_response(200) |> token()
      assert html_response(post(browser, "/o/answer/delete", %{"form" => form}), 200) =~ "deleted"
      assert responses(poll) == []
    end

    test "takes no answers without the texts of the privacy notice", %{project: project} do
      poll = open_poll!(project)
      form = form(poll)
      put_env(KeilaWeb.OpenPollNotice, texts: nil)

      assert html_response(get(build_conn(), path(poll)), 200) =~ "not available"
      assert html_response(get(build_conn(), path(poll) <> "/privacy"), 200) =~ "not available"
      html = html_response(send_form(poll, form), 409)
      assert html =~ "not available"
      assert html =~ "Nothing was saved."
      assert responses(poll) == []
    end

    test "says when the maximum is reached", %{project: project} do
      poll = open_poll!(project, %{}, %{"max_responses" => 1})
      form = form(poll)
      response = respond!(poll)

      html = html_response(get(build_conn(), path(poll)), 200)
      assert html =~ "This poll takes no more answers."
      refute html =~ "open-poll-form"
      assert html_response(send_form(poll, form), 409) =~ "Nothing was saved."

      # The person who has answered can still change the answer
      html = response |> open_link() |> get("/o/answer/edit") |> html_response(200)
      assert html =~ "Save changes"
    end
  end

  describe "after the end" do
    test "shows the fixed date and never a reason for missing numbers", %{project: project} do
      poll = open_poll!(project)
      respond!(poll)
      [first | _] = poll.options
      {:ok, _} = Polls.close_poll(poll, first.id)

      html = html_response(get(build_conn(), path(poll)), 200)
      assert html =~ "This poll has ended."
      assert html =~ "The date has been fixed:"
      assert html =~ "No numbers are shown for this poll."
      refute html =~ "open-poll-form"
      refute html =~ "A. B."
    end

    test "shows counts from five answers on, and none after a deletion", %{project: project} do
      poll = open_poll!(project, %{}, %{"show_totals" => true})
      assert html_response(get(build_conn(), path(poll)), 200) =~ "[PLACEHOLDER: counts]"
      [response | _] = for n <- 1..5, do: respond!(poll, "P#{n}")
      set_end!(poll, DateTime.add(DateTime.utc_now(:second), -60))

      html = text(html_response(get(build_conn(), path(poll)), 200))
      assert html =~ "Yes: 5 · If need be: 0 · No: 0"
      assert html =~ "Yes: 0 · If need be: 0 · No: 5"

      :ok = Open.delete_response(poll, response.id)
      html = text(html_response(get(build_conn(), path(poll)), 200))
      assert html =~ "No numbers are shown for this poll."
      refute html =~ "Yes:"
    end
  end

  describe "right after the end" do
    test "says that the counts follow, only when the poll shows some", %{project: project} do
      for {show_totals, expected} <- [
            {true, "The answers are still being counted."},
            {false, "No numbers are shown for this poll."}
          ] do
        poll = open_poll!(project, %{}, %{"show_totals" => show_totals})
        response = respond!(poll)
        set_end!(poll, DateTime.add(DateTime.utc_now(:second), -5))
        assert html_response(get(build_conn(), path(poll)), 200) =~ expected

        # Hidden for good after a deletion
        :ok = Open.delete_response(poll, response.id)
        html = html_response(get(build_conn(), path(poll)), 200)
        assert html =~ "No numbers are shown for this poll."
      end
    end
  end

  describe "sending an answer" do
    test "stores it and shows the personal link at once", %{project: project} do
      poll = open_poll!(project)
      conn = send_form(poll, form(poll))
      html = html_response(conn, 200)

      assert html =~ "Thank you, your answer is saved."
      assert [%{name: "A. B.", email: nil} = response] = responses(poll)
      assert link_path(html) == link_path(response)

      # The link works in a browser that keeps no cookie of this page
      browser = open_link(response)
      assert html_response(get(browser, "/o/answer"), 200) =~ "A. B."
    end

    test "sets only the short cookie of these pages", %{project: project} do
      poll = open_poll!(project)
      conn = send_form(poll, form(poll))

      assert [cookie] = get_resp_header(conn, "set-cookie")
      assert cookie =~ ~r/\A#{@cookie}=/
      assert cookie =~ "path=/o;"
      assert cookie =~ "max-age=7200"
      assert cookie =~ "HttpOnly"
      assert cookie =~ "SameSite=Lax"
      refute cookie =~ "secure"

      # Encrypted: the id of the answer is not in it
      [response] = responses(poll)
      refute cookie =~ to_string(response.id)
      refute cookie =~ Base.encode64(to_string(response.id), padding: false)

      put_env_endpoint_https()
      assert [cookie] = get_resp_header(send_form(poll, form(poll)), "set-cookie")
      assert cookie =~ "secure"
    end

    test "stores the same form once, also after the end", %{project: project} do
      poll = open_poll!(project)
      form = form(poll)
      first = html_response(send_form(poll, form), 200)

      again =
        html_response(send_form(poll, form, %{"name" => "Other", "answers" => %{}}), 200)

      assert again =~ "This answer is already saved. Changes from this form were not applied."
      assert again =~ "Enter another answer"
      assert link_path(again) == link_path(first)
      assert [%{name: "A. B."}] = responses(poll)

      set_end!(poll, DateTime.add(DateTime.utc_now(:second), -60))
      html = html_response(send_form(poll, form), 200)
      assert link_path(html) == link_path(first)
      assert html =~ "you can still delete it"
    end

    test "finds the stored answer again when the poll takes no answers any more", ctx do
      changes = [
        fn poll -> Open.answer_sensitive_question(poll, :unsure, nil) end,
        fn _poll -> put_env(KeilaWeb.OpenPollNotice, texts: nil) end
      ]

      for change <- changes do
        poll = open_poll!(ctx.project)
        form = form(poll)
        path = poll |> send_form(form) |> html_response(200) |> link_path()
        change.(poll)

        html = html_response(send_form(poll, form), 200)
        assert html =~ "already saved"
        refute html =~ "Nothing was saved."
        assert link_path(html) == path
        assert [_] = responses(poll)
      end
    end

    test "says that nothing was saved behind a replaced link only when it is true", ctx do
      poll = open_poll!(ctx.project)
      old_path = path(poll)
      [sent, unsent] = [form(poll), form(poll)]
      assert html_response(send_form(poll, sent), 200)
      {:ok, _} = Open.renew_public_key(poll)

      send_again = &post(build_conn(), old_path, fields(poll, %{"form" => &1}))
      refute html_response(send_again.(sent), 404) =~ "Nothing was saved."
      assert html_response(send_again.(unsent), 404) =~ "Nothing was saved."
    end

    test "keeps what was entered when the name is missing or no name", %{project: project} do
      poll = open_poll!(project)
      [first | _] = poll.options

      for {name, message} <- [
            {" ", "Please enter a name or initials."},
            {"https://spam.example", "Please enter only a name or initials"},
            {String.duplicate("a", 101), "Please enter only a name or initials"}
          ] do
        html = html_response(send_form(poll, form(poll), %{"name" => name}), 422)
        document = Floki.parse_document!(html)

        assert html =~ message
        assert Floki.attribute(document, "#open-poll-name", "value") == [name]
        assert Floki.attribute(document, "input[checked]", "name") == ["answers[#{first.id}]"]
        assert [_] = Floki.find(document, "#message a[href='#open-poll-name']")
      end

      assert responses(poll) == []
    end

    test "does not accept other shapes of parameters", %{project: project} do
      poll = open_poll!(project)

      for attrs <- [
            %{"name" => %{"a" => "b"}},
            %{"answers" => "yes"},
            %{"answers" => %{"x" => "yes"}},
            %{"answers" => %{to_string(hd(poll.options).id) => ["yes"]}}
          ],
          do: assert(html_response(send_form(poll, form(poll), attrs), 422))

      assert responses(poll) == []
    end

    test "asks for an address only when the poll has a sender", %{project: project} do
      html =
        project |> open_poll!() |> path() |> then(&get(build_conn(), &1)) |> html_response(200)

      for name <- ~w(email wants_link wants_date), do: assert(html =~ ~s(name="#{name}"))
      refute html =~ ~r/<input[^>]*type="checkbox"[^>]*checked/

      # The answers are gone when the poll ends, so nobody could be told a date
      short = open_poll!(project, %{}, %{"retention_days" => 0})
      html = build_conn() |> get(path(short)) |> html_response(200)
      assert html =~ ~s(name="wants_link")
      refute html =~ ~s(name="wants_date")
      attrs = %{"email" => "a@example.org", "wants_date" => "true"}
      assert short |> send_form(form(short), attrs) |> html_response(422)

      without = open_poll!(project, %{"sender_id" => nil})
      refute build_conn() |> get(path(without)) |> html_response(200) =~ ~s(name="email")
      html = without |> send_form(form(without), attrs) |> html_response(409)
      assert html =~ "This poll cannot send emails any more."
      assert responses(short) ++ responses(without) == []
    end

    test "stores the address with what it is for and says that an email comes", %{
      project: project
    } do
      poll = open_poll!(project)
      attrs = %{"email" => "Zoe@example.org", "wants_date" => "true"}
      html = poll |> send_form(form(poll), attrs) |> html_response(200)

      assert html =~ "If the address is correct, you get an email shortly."
      refute html =~ "zoe@example.org"
      assert [%{email: "zoe@example.org", wants_link: false, wants_date: true}] = responses(poll)

      refute poll |> send_form(form(poll)) |> html_response(200) =~ "you get an email shortly"

      # Programs see the same
      html =
        poll
        |> send_form(form(poll), Map.put(attrs, "extra_details", "x"))
        |> html_response(200)

      assert html =~ "you get an email shortly"
      assert length(responses(poll)) == 2
    end

    test "says what is wrong with the address and keeps what was entered", %{project: project} do
      poll = open_poll!(project)

      for {attrs, error} <- [
            {%{"wants_link" => "true"}, "Please enter the email address, or"},
            {%{"email" => "nobody", "wants_link" => "true"}, "Please check the email address."},
            {%{"email" => "a@example.org"}, "Please tick what we may send you"}
          ] do
        html = poll |> send_form(form(poll), attrs) |> html_response(422)
        assert html =~ error
        assert html =~ ~s(href="#open-poll-email")
        assert html =~ ~s(value="#{attrs["email"]}")
        assert html =~ ~r/name="wants_link"[^>]*checked/ == Map.has_key?(attrs, "wants_link")
      end

      assert html_response(send_form(poll, form(poll), %{"email" => %{"a" => "b"}}), 200)
      assert [%{email: nil}] = responses(poll)
    end

    test "an address cannot be changed later", %{project: project} do
      poll = open_poll!(project)
      conn = poll |> respond!() |> open_link() |> get("/o/answer/edit")
      html = html_response(conn, 200)
      refute html =~ ~s(name="email")

      attrs = %{"form" => token(html), "email" => "a@example.org", "wants_link" => "true"}
      assert conn |> recycle() |> post("/o/answer", fields(poll, attrs)) |> html_response(200)
      assert [%{email: nil, wants_link: false}] = responses(poll)
    end

    test "refuses a form without a token, of another poll or of an answer", %{project: project} do
      poll = open_poll!(project)
      other = open_poll!(project)
      response = respond!(other)
      own = OpenPollAccess.form_token({:change, response.id}, Open.shown(poll))

      for token <- [nil, "x", ["x"], form(other), own] do
        html = html_response(send_form(poll, token), 409)
        assert html =~ "The form was open for too long."
        assert html =~ ~s(value="A. B.")
      end

      assert responses(poll) == []
    end

    test "takes an expired form again without a second answer", %{project: project} do
      poll = open_poll!(project)
      key = OpenResponse.new_link_key()
      yesterday = System.system_time(:second) - 25 * 3600
      old = OpenPollAccess.form_token({:new, poll.id, key}, Open.shown(poll), yesterday)

      html = html_response(send_form(poll, old), 409)
      assert html =~ "The form was open for too long."
      assert responses(poll) == []

      assert html_response(send_form(poll, token(html)), 200) =~ "your answer is saved"
      assert html_response(send_form(poll, old), 200) =~ "already saved"
      assert [_] = responses(poll)
    end

    test "stores nothing when the hidden field is filled in", %{project: project} do
      poll = open_poll!(project)
      conn = send_form(poll, form(poll), %{"extra_details" => "Buy now"})
      html = html_response(conn, 200)

      assert html =~ "Thank you, your answer is saved."
      refute conn.resp_cookies[@cookie][:value]
      assert responses(poll) == []
      assert html_response(get(build_conn(), link_path(html)), 404) =~ "There is no answer"
    end

    test "the page for a filled hidden field does not lead to an earlier answer", ctx do
      poll = open_poll!(ctx.project)
      browser = poll |> respond!() |> open_link()
      fields = fields(poll, %{"form" => form(poll), "extra_details" => "Buy now"})

      conn = post(browser, path(poll), fields)
      assert html_response(conn, 200) =~ "Thank you, your answer is saved."
      assert conn |> recycle() |> get("/o/answer/delete") |> html_response(403)
      assert [_] = responses(poll)
    end
  end

  describe "a poll that changed while the form was open" do
    # Nobody has answered yet, so the organiser may still change every promise.
    for {name, params} <- [
          {"longer time until deletion", %{"retention_days" => 60, "retention_reason" => "Trip"}},
          {"shorter time until deletion", %{"retention_days" => 5}},
          {"counts that are shown", %{"show_totals" => true}}
        ] do
      test "stores no first answer: #{name}", %{project: project} do
        poll = open_poll!(project)
        form = form(poll)
        {:ok, settings} = Open.update_settings(poll, unquote(Macro.escape(params)))

        html = html_response(send_form(poll, form), 409)
        assert html =~ "The end of the poll, the time until deletion or whether numbers are shown"
        assert html =~ "[PLACEHOLDER: first level, #{settings.retention_days} days]"
        assert html =~ "[PLACEHOLDER: counts]" == settings.show_totals
        # Nothing has to be chosen again
        refute html =~ "Please choose again."
        assert html =~ "checked"

        assert responses(poll) == []
        assert Open.settings(poll).first_response_at == nil

        # Sent again, the new terms were on the page
        assert html_response(send_form(poll, token(html)), 200) =~ "your answer is saved"
      end
    end

    test "stores no first answer: later end", %{project: project} do
      poll = open_poll!(project)
      form = form(poll)
      {:ok, _} = Polls.update_poll(poll, %{"closes_at" => in_days(7)})
      {:ok, _} = Open.answer_sensitive_question(poll, :no, nil)

      assert html_response(send_form(poll, form), 409) =~ "The end of the poll"
      assert responses(poll) == []
    end

    test "stores no answer to another title, place or description", %{project: project} do
      for change <- [
            %{"title" => "Party congress"},
            %{"location" => "Paris"},
            %{"description" => "Bring your passport"}
          ] do
        poll = open_poll!(project, %{"location" => "Esch"})
        form = form(poll)
        {:ok, _} = Polls.update_poll(poll, change, %{sensitive_answer: :no})

        html = html_response(send_form(poll, form), 409)
        assert html =~ "The title, the place or the description"
        assert html =~ hd(Map.values(change))
        assert responses(poll) == []
        assert html_response(send_form(poll, token(html)), 200) =~ "your answer is saved"
      end
    end

    test "names the terms also when something else is wrong", %{project: project} do
      poll = open_poll!(project)
      form = form(poll)
      {:ok, _} = Open.update_settings(poll, %{"show_totals" => true})

      assert html_response(send_form(poll, form, %{"name" => ""}), 409) =~ "The end of the poll"
      assert responses(poll) == []
    end

    test "asks only for changed dates again", %{project: project} do
      poll = open_poll!(project)
      [first, second, third] = poll.options
      form = form(poll)

      options = [
        %{"id" => first.id, "starts_at" => first.starts_at},
        %{"id" => second.id, "starts_at" => DateTime.add(second.starts_at, 3600)},
        %{"id" => third.id, "starts_at" => third.starts_at}
      ]

      {:ok, _} = Polls.update_poll(poll, %{"options" => options}, %{sensitive_answer: :no})
      answers = for option <- poll.options, into: %{}, do: {to_string(option.id), "yes"}
      html = html_response(send_form(poll, form, %{"answers" => answers}), 409)
      document = Floki.parse_document!(html)

      assert html =~ "The poll has been changed in the meantime."
      assert [_] = Floki.find(document, "#poll-date-#{second.id}-again")

      assert Floki.attribute(document, "input[checked]", "name") ==
               ["answers[#{first.id}]", "answers[#{third.id}]"]

      assert responses(poll) == []
    end

    test "asks again for an answer that is no longer offered", %{project: project} do
      poll = open_poll!(project)
      [first | _] = poll.options
      form = form(poll)
      {:ok, _} = Polls.update_poll(poll, %{"allow_maybe" => false})

      answers = %{to_string(first.id) => "maybe"}
      html = html_response(send_form(poll, form, %{"answers" => answers}), 409)
      assert html =~ "poll-date-#{first.id}-again"
      assert responses(poll) == []
    end
  end

  describe "the own answer" do
    setup %{project: project} do
      poll = open_poll!(project)
      response = respond!(poll)
      %{poll: poll, response: response, browser: open_link(response)}
    end

    test "opens with the link, which itself changes nothing", %{poll: poll, response: response} do
      conn = get(build_conn(), link_path(response))
      assert redirected_to(conn) == "/o/answer"
      assert [cookie] = get_resp_header(conn, "set-cookie")
      assert cookie =~ @cookie

      html = conn |> recycle() |> get("/o/answer") |> html_response(200)
      assert html =~ "Your answer: Next hike"
      assert link_path(html) == link_path(response)
      # The public link may have been replaced to keep this person out
      refute html =~ Open.settings(poll).public_key
      assert [%{updated_at: updated_at}] = responses(poll)
      assert updated_at == response.updated_at
    end

    test "refuses a wrong link", %{response: response} do
      ["", "o", "a", key, hmac] = String.split(link_path(response), "/")
      other = Base.url_encode64(OpenResponse.new_link_key(), padding: false)

      for path <- ["/o/a/#{key}/x", "/o/a/#{other}/#{hmac}", "/o/a/x/#{hmac}"] do
        conn = get(build_conn(), path)
        assert html_response(conn, 404) =~ "There is no answer for this link."
        assert get_resp_header(conn, "set-cookie") == []
      end
    end

    test "needs the cookie", %{response: response} do
      message = "Please open your personal link again."

      for path <- ["/o/answer", "/o/answer/edit", "/o/answer/delete", "/o/answer/privacy"],
          do: assert(html_response(get(build_conn(), path), 403) =~ message)

      forged = put_req_cookie(build_conn(), @cookie, to_string(response.id))
      assert html_response(get(forged, "/o/answer"), 403) =~ message
      assert html_response(post(build_conn(), "/o/answer", %{}), 403) =~ message
    end

    test "can be changed", %{poll: poll, browser: browser} do
      [_, second, _] = poll.options
      html = browser |> get("/o/answer/edit") |> html_response(200)
      assert html =~ ~s(value="A. B.")
      assert html =~ "[PLACEHOLDER: first level"
      refute html =~ Open.settings(poll).public_key

      params = %{
        "form" => token(html),
        "name" => "C. D.",
        "answers" => %{to_string(second.id) => "maybe"}
      }

      html = browser |> post("/o/answer", params) |> html_response(200)
      assert html =~ "Your changes are saved."
      assert [%{name: "C. D."} = response] = responses(poll)

      assert [:no, :maybe, :no] ==
               for(option <- poll.options, do: answer_of(response, option))
    end

    test "is not changed by the form of another answer", ctx do
      %{poll: poll, browser: browser} = ctx
      old_form = browser |> get("/o/answer/edit") |> html_response(200) |> token()
      old_delete = browser |> get("/o/answer/delete") |> html_response(200) |> token()
      other = respond!(poll, "Other")
      browser = open_link(other)

      for {path, token} <- [
            {"/o/answer", old_form},
            {"/o/answer", old_delete},
            {"/o/answer", form(poll)},
            {"/o/answer/delete", old_delete},
            {"/o/answer/delete", nil}
          ] do
        html = browser |> post(path, fields(poll, %{"form" => token})) |> html_response(409)
        assert html =~ "Another answer is now open in this browser."
      end

      assert ["A. B.", "Other"] == poll |> responses() |> Enum.map(& &1.name) |> Enum.sort()
    end

    test "can only be deleted after the end", %{poll: poll, browser: browser} do
      form = browser |> get("/o/answer/edit") |> html_response(200) |> token()
      set_end!(poll, DateTime.add(DateTime.utc_now(:second), -60))

      assert browser |> get("/o/answer") |> html_response(200) =~ "you can still delete it"
      assert browser |> get("/o/answer/edit") |> html_response(200) =~ "you can still delete it"

      params = fields(poll, %{"form" => form, "name" => "New"})
      assert browser |> post("/o/answer", params) |> html_response(409) =~ "Nothing was saved."
      assert [%{name: "A. B."}] = responses(poll)

      # Opening the page to delete does not delete
      form = browser |> get("/o/answer/delete") |> html_response(200) |> token()
      assert [_] = responses(poll)

      conn = post(browser, "/o/answer/delete", %{"form" => form})
      assert html_response(conn, 200) =~ "Your answer has been deleted."
      assert [cookie] = get_resp_header(conn, "set-cookie")
      assert cookie =~ "max-age=0"
      assert responses(poll) == []
    end

    test "is gone after its deletion", %{poll: poll, response: response, browser: browser} do
      :ok = Open.delete_response(poll, response.id)
      message = "There is no answer for this link."

      assert browser |> get("/o/answer") |> html_response(404) =~ message
      assert build_conn() |> get(link_path(response)) |> html_response(404) =~ message
    end

    test "is gone from the deletion date on, also when it is still stored", ctx do
      %{poll: poll, browser: browser} = ctx
      # Less than a day late, so that nothing else is locked
      set_end!(poll, DateTime.add(DateTime.utc_now(:second), -30 * 86_400 - 60))

      assert browser |> get("/o/answer") |> html_response(404) =~ "There is no answer"
      assert [_] = responses(poll)
    end

    test "names a time that fits when answers are deleted at the end", %{project: project} do
      poll = open_poll!(project, %{}, %{"retention_days" => 0})
      html = poll |> respond!() |> open_link() |> get("/o/answer") |> html_response(200)
      assert html =~ "you can change or delete your answer until"
      refute html =~ "still delete it after that"
    end
  end

  describe "protection" do
    test "sets no general session cookie anywhere under /o", %{project: project} do
      poll = open_poll!(project)
      response = respond!(poll)
      browser = open_link(response)

      conns = [
        get(build_conn(), path(poll) <> "?lang=de"),
        get(build_conn(), path(poll) <> "/privacy"),
        get(build_conn(), "/o/p/unknown"),
        send_form(poll, form(poll)),
        get(build_conn(), link_path(response)),
        get(build_conn(), "/o/answer"),
        get(browser, "/o/answer"),
        get(browser, "/o/answer/edit"),
        get(browser, "/o/answer/privacy"),
        get(browser, "/o/answer/delete"),
        post(browser, "/o/answer", %{}),
        post(browser, "/o/answer/delete", %{})
      ]

      for conn <- conns,
          cookie <- get_resp_header(conn, "set-cookie"),
          do: assert(cookie =~ ~r/\A#{@cookie}=/)
    end

    test "logs no key, name, address or answer", %{project: project} do
      put_env(KeilaWeb.LoginBrake, trusted_proxies: ["127.0.0.1"])
      level = Logger.level()
      on_exit(fn -> Logger.configure(level: level) end)

      poll = open_poll!(project)
      public_key = Open.settings(poll).public_key
      [first | _] = poll.options
      visitor = fn conn -> put_req_header(conn, "x-forwarded-for", "203.0.113.77") end

      log =
        capture_log(fn ->
          Logger.configure(level: :debug)
          html = build_conn() |> visitor.() |> get(path(poll)) |> html_response(200)

          params = %{
            "form" => token(html),
            "name" => "Zebulon",
            "answers" => %{to_string(first.id) => "maybe"}
          }

          html = build_conn() |> visitor.() |> post(path(poll), params) |> html_response(200)
          browser = build_conn() |> visitor.() |> get(link_path(html)) |> recycle()
          edit = browser |> get("/o/answer/edit") |> html_response(200)

          params = %{params | "form" => token(edit), "name" => "Zacharias"}
          assert browser |> post("/o/answer", params) |> html_response(200)
          Logger.configure(level: :warning)
          send(self(), {:html, html})
        end)

      assert_received {:html, html}
      [_, "o", "a", link_key, hmac] = html |> link_path() |> String.split("/")
      assert log =~ "QUERY OK"

      secrets = [public_key, link_key, hmac, "Zebulon", "Zacharias", "203.0.113.77"]
      for secret <- secrets, do: refute(log =~ secret)
      refute log =~ inspect(Base.url_decode64!(link_key, padding: false))
      refute log =~ ~r/(?<!allow_)maybe/
      refute log =~ ~r{(GET|POST) /o/}
    end

    test "limits answers per poll and keeps what was entered", %{project: project} do
      put_env(OpenPollAccess, answers_per_poll: {1, 3_600_000})
      poll = open_poll!(project)
      other = open_poll!(project)

      assert html_response(send_form(poll, form(poll)), 200)
      html = html_response(send_form(poll, form(poll), %{"name" => "Second"}), 429)
      assert html =~ "There are a lot of requests at the moment."
      assert html =~ ~s(value="Second")
      assert [_] = responses(poll)

      assert html_response(send_form(other, form(other)), 200) =~ "your answer is saved"
    end

    test "the same form sent again does not use up the limit of the poll", %{project: project} do
      put_env(OpenPollAccess, answers_per_poll: {2, 3_600_000})
      poll = open_poll!(project)
      form = form(poll)

      for _ <- 1..5, do: assert(html_response(send_form(poll, form), 200))
      assert html_response(send_form(poll, form(poll)), 200) =~ "your answer is saved"
      assert html_response(send_form(poll, form(poll)), 429)
      # Its personal link can still be shown again
      assert html_response(send_form(poll, form), 200) =~ "already saved"
    end

    test "counts an IPv6 network as one visitor", %{project: project} do
      put_env(KeilaWeb.LoginBrake, trusted_proxies: ["127.0.0.1"])
      put_env(OpenPollAccess, views_per_visitor: {2, 60_000})
      poll = open_poll!(project)

      visit = fn ip ->
        (build_conn() |> put_req_header("x-forwarded-for", ip) |> get(path(poll))).status
      end

      assert visit.("2001:db8:0:1::1") == 200
      assert visit.("2001:db8:0:1:ffff::2") == 200
      assert visit.("2001:db8:0:1::3") == 429
      assert visit.("2001:db8:0:2::1") == 200
    end

    test "limits visitors one by one", %{project: project} do
      put_env(KeilaWeb.LoginBrake, trusted_proxies: ["127.0.0.1"])
      put_env(OpenPollAccess, views_per_visitor: {2, 60_000})
      poll = open_poll!(project)

      visit = fn ip ->
        build_conn() |> put_req_header("x-forwarded-for", ip) |> get(path(poll))
      end

      for _ <- 1..2, do: assert(visit.("203.0.113.1").status == 200)
      assert html_response(visit.("203.0.113.1"), 429) =~ "Please try again in a few minutes."
      assert visit.("203.0.113.2").status == 200

      # No counter names the address
      refute inspect(:ets.tab2list(:ex_rated_buckets), limit: :infinity) =~ "203.0.113."
    end

    test "a flood on a poll blocks neither own answers nor other links", %{project: project} do
      put_env(OpenPollAccess, views_per_poll: {1, 60_000})
      poll = open_poll!(project)
      response = respond!(poll)

      assert get(build_conn(), path(poll)).status == 200
      assert get(build_conn(), path(poll)).status == 429

      assert response |> open_link() |> get("/o/answer") |> html_response(200)
      assert KeilaWeb.PublicLinks.within_limits?(nil)
    end

    test "takes nothing in the demo", %{project: project} do
      poll = open_poll!(project)
      response = respond!(poll)
      form = form(poll)
      browser = open_link(response)
      delete = browser |> get("/o/answer/delete") |> html_response(200) |> token()
      System.put_env("DEMO_MODE", "true")
      on_exit(fn -> System.delete_env("DEMO_MODE") end)
      assert Keila.Demo.enabled?()

      assert html_response(get(build_conn(), path(poll)), 200) =~ "not available"
      assert html_response(send_form(poll, form), 403) =~ "not available"
      assert browser |> post("/o/answer/delete", %{"form" => delete}) |> html_response(403)
      assert browser |> post("/o/answer", %{}) |> html_response(403)
      assert [_] = responses(poll)
    end
  end

  describe "the preview for organisers" do
    test "draws the form without a way to send it", %{project: project} do
      poll = open_poll!(project, %{"location" => "Club house"})
      assigns = %{poll: poll, settings: Open.settings(poll)}

      html =
        rendered_to_string(~H"""
        <KeilaWeb.OpenPollPage.form_page poll={@poll} settings={@settings} preview />
        """)

      page = Floki.parse_document!(html)
      assert text(html) =~ "Club house"
      assert [_] = Floki.find(page, "button[disabled]")
      assert Floki.attribute(page, "form", "action") == []
      assert Floki.attribute(page, "form", "method") == []
      assert Floki.find(page, ~s{input[name="form"]}) == []
    end
  end

  defp answer_of(response, option) do
    Repo.preload(response, :votes, force: true).votes
    |> Enum.find(&(&1.option_id == option.id))
    |> Map.fetch!(:answer)
  end

  defp put_env_endpoint_https do
    url = KeilaWeb.Endpoint.config(:url)
    config = Application.get_env(:keila, KeilaWeb.Endpoint)
    secure = Keyword.put(config, :url, Keyword.put(url, :scheme, "https"))
    KeilaWeb.Endpoint.config_change([{KeilaWeb.Endpoint, secure}], [])
    on_exit(fn -> KeilaWeb.Endpoint.config_change([{KeilaWeb.Endpoint, config}], []) end)
  end

  describe "the link of the email" do
    setup %{project: project} do
      poll = open_poll!(project)
      attrs = %{"email" => "zoe@example.org", "wants_date" => "true"}
      %{poll: poll, response: respond!(poll, "Zenobia", attrs)}
    end

    defp email_path(response), do: URI.parse(Open.email_url(response)).path
    defp open_email(response), do: build_conn() |> get(email_path(response)) |> recycle()

    defp question(conn), do: get(conn, "/o/email")

    test "asks first and changes nothing by being opened", %{poll: poll, response: response} do
      conn = get(build_conn(), email_path(response))
      assert redirected_to(conn) == "/o/email"

      conn = conn |> recycle() |> question()
      html = html_response(conn, 200)
      assert html =~ "Is this answer yours?"
      refute html =~ "Zenobia"
      refute html =~ "zoe@example.org"
      refute html =~ link_path(response)

      # The answer itself stays closed
      for path <- ~w(/o/answer /o/answer/edit /o/answer/delete),
          do: assert(conn |> recycle() |> get(path) |> redirected_to() == "/o/email")

      for path <- ~w(/o/answer /o/answer/delete) do
        conn = conn |> recycle() |> post(path, %{"form" => token(html)})
        assert html_response(conn, 403)
      end

      assert conn |> recycle() |> get("/o/answer/privacy") |> html_response(200) =~
               ~s(href="/o/email")

      assert [%{email_confirmed_at: nil, email: "zoe@example.org"}] = responses(poll)
    end

    test "confirms the address and opens the answer", %{poll: poll, response: response} do
      conn = response |> open_email() |> question()
      token = conn |> html_response(200) |> token()
      conn = conn |> recycle() |> post("/o/email", %{"form" => token})
      html = html_response(conn, 200)

      assert html =~ "We send you an email once the date is fixed."
      assert html =~ "Zenobia"
      assert [%{email_confirmed_at: %DateTime{}, email: "zoe@example.org"}] = responses(poll)

      assert conn |> recycle() |> get("/o/answer") |> html_response(200)
      # Going back, or opening the link again, does not ask again
      assert conn |> recycle() |> question() |> redirected_to() == "/o/answer"
      assert response |> open_email() |> question() |> redirected_to() == "/o/answer"
    end

    test "reports that the answer is somebody else's", %{poll: poll, response: response} do
      conn = response |> open_email() |> question()
      token = conn |> html_response(200) |> token()
      again = recycle(conn)
      conn = conn |> recycle() |> post("/o/email/report", %{"form" => token})

      assert html_response(conn, 200) =~ "Thank you for telling us."
      assert responses(poll) == []
      assert Open.settings(poll).reported_count == 1

      # Sent twice
      assert again |> post("/o/email/report", %{"form" => token}) |> html_response(404)
      assert build_conn() |> get(email_path(response)) |> html_response(404)
      assert Open.settings(poll).reported_count == 1
    end

    test "cannot be replaced by the link on the page", %{poll: poll, response: response} do
      [_, _, _, key, page_hmac] = String.split(link_path(response), "/")
      [_, _, _, ^key, email_hmac] = String.split(email_path(response), "/")

      assert build_conn() |> get("/o/m/#{key}/#{page_hmac}") |> html_response(404)
      assert build_conn() |> get("/o/a/#{key}/#{email_hmac}") |> html_response(404)

      token = OpenPollAccess.form_token({:email, response.id})

      for path <- ~w(/o/email /o/email/report),
          do: assert(response |> open_link() |> post(path, %{"form" => token}) |> response(403))

      assert [%{email_confirmed_at: nil}] = responses(poll)
      assert Open.settings(poll).reported_count == 0
    end

    test "needs the form of the same answer", %{poll: poll, response: response} do
      other = respond!(poll)

      for token <- [
            nil,
            "x",
            OpenPollAccess.form_token({:email, other.id}),
            OpenPollAccess.form_token({:delete, response.id})
          ],
          path <- ~w(/o/email /o/email/report),
          do: assert(response |> open_email() |> post(path, %{"form" => token}) |> response(409))

      assert length(responses(poll)) == 2
    end

    test "is not in the log", %{response: response} do
      level = Logger.level()
      Logger.configure(level: :debug)
      on_exit(fn -> Logger.configure(level: level) end)

      log =
        capture_log([level: :debug], fn ->
          conn = response |> open_email() |> question()
          token = conn |> html_response(200) |> token()
          conn |> recycle() |> post("/o/email", %{"form" => token}) |> html_response(200)
        end)

      [_, _, _, key, hmac] = String.split(email_path(response), "/")
      for text <- [key, hmac, "zoe@example.org", "Zenobia"], do: refute(log =~ text)
    end
  end
end
