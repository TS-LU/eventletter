defmodule KeilaWeb.OpenPollControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  import Keila.OpenPollsTestHelper

  alias Keila.{Polls, Repo, Roles}
  alias Keila.Polls.Open

  setup %{conn: conn} do
    {user, other_user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    open_polls_ready!(project)
    %{conn: conn, project: project, user: user, other_user: other_user}
  end

  defp page(conn, path), do: conn |> get(path) |> html_response(200)
  defp show(conn, poll), do: Routes.poll_path(conn, :show, poll.project_id, poll.id)

  defp flash(conn, kind), do: Phoenix.Flash.get(conn.assigns.flash, kind)

  # What the form sends for a draft with one date.
  defp form(extra) do
    Map.merge(
      %{
        "audience" => "open",
        "title" => "Next hike",
        "time_zone" => "Europe/Luxembourg",
        "closes_at_local" => "",
        "sensitive_answer" => "no",
        "options" => %{"0" => %{"date" => "2099-03-02", "start" => "19:30", "end" => "21:00"}},
        "open" => %{"retention_days" => "30", "show_totals" => "false", "max_responses" => "100"}
      },
      extra
    )
  end

  # The form of a running poll, with its dates as they are.
  defp running_form(poll, extra) do
    options =
      for {option, n} <- Enum.with_index(poll.options), into: %{} do
        {"#{n}",
         %{
           "id" => option.id,
           "date" => Calendar.strftime(option.starts_at, "%Y-%m-%d"),
           "start" => Calendar.strftime(option.starts_at, "%H:%M")
         }}
      end

    %{
      "title" => poll.title,
      "time_zone" => poll.time_zone,
      "closes_at_local" => Calendar.strftime(poll.closes_at, "%Y-%m-%dT%H:%M"),
      "options" => options
    }
    |> Map.merge(extra)
  end

  defp running_poll!(project, settings \\ %{}),
    do: open_poll!(project, %{"time_zone" => "Etc/UTC"}, settings)

  defp put_poll(conn, poll, params),
    do: put(conn, Routes.poll_path(conn, :update, poll.project_id, poll.id), %{"poll" => params})

  defp as(role, project, user) do
    other = insert!(:activated_user)
    :ok = Roles.add_member(project, other.email, :responsible)
    :ok = Roles.set_role(project, user.id, role)
  end

  defp ago(seconds), do: DateTime.add(DateTime.utc_now(:second), -seconds, :second)

  describe "the form" do
    test "offers both audiences and presets no answer to the question", context do
      %{conn: conn, project: project} = context
      html = conn |> page(Routes.poll_path(conn, :new, project.id)) |> Floki.parse_document!()

      assert [_] = Floki.find(html, "#poll-audience-invited[checked]")
      assert [_] = Floki.find(html, "#poll-audience-open:not([disabled])")
      assert [_, _, _] = Floki.find(html, "[name='poll[sensitive_answer]']")
      assert [] = Floki.find(html, "[name='poll[sensitive_answer]'][checked]")
      assert [] = Floki.find(html, "#poll-audience-details")
    end

    test "is as before for other kinds and when switched off", %{conn: conn, project: project} do
      new = Routes.poll_path(conn, :new, project.id)
      refute page(conn, new <> "?kind=vote") =~ "poll[audience]"

      Application.put_env(:keila, Open, enabled: false)
      on_exit(fn -> Application.put_env(:keila, Open, enabled: true) end)
      refute page(conn, new) =~ "poll[audience]"

      conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => form(%{})})
      assert flash(conn, :error)
      assert Polls.list_project_polls(project.id, archived: false) == []
    end

    test "names missing privacy details, and locks the choice for a special purpose", context do
      %{conn: conn, project: project} = context
      new = Routes.poll_path(conn, :new, project.id)

      Keila.EventsTestHelper.privacy_ready!(project, %{"privacy_url" => ""})
      assert page(conn, new) =~ "poll-audience-details"

      Keila.EventsTestHelper.privacy_ready!(project, %{"organisation_purposes" => ["political"]})
      html = conn |> page(new) |> Floki.parse_document!()
      assert [_] = Floki.find(html, "#poll-audience-open[disabled]")
      assert Floki.text(Floki.find(html, "#poll-audience-lock")) =~ "Because of the purpose"

      conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => form(%{})})
      assert flash(conn, :error) =~ "Because of the purpose"
      assert Polls.list_project_polls(project.id, archived: false) == []
    end

    test "creates an open draft that ends at its last date", context do
      %{conn: conn, project: project, user: user} = context
      # Fields of the other audience are sent, too, when CSS cannot hide them
      params = form(%{"anonymous" => "true", "show_names" => "true", "allow_remarks" => "true"})
      conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})

      assert [poll] = Polls.list_project_polls(project.id, archived: false)
      assert redirected_to(conn) == show(conn, poll)
      assert poll.closes_at == ~U[2099-03-02 18:30:00Z]
      refute poll.anonymous or poll.show_names or poll.allow_remarks

      settings = Open.settings(poll)
      assert settings.sensitive_answer == :no
      assert settings.sensitive_answered_by_id == user.id
      assert Open.missing(poll) == []
    end

    test "keeps what was typed when a setting is wrong", %{conn: conn, project: project} do
      params =
        form(%{
          "title" => "Kept title",
          "open" => %{"retention_days" => "45", "max_responses" => "x"}
        })

      conn = post(conn, Routes.poll_path(conn, :create, project.id), %{"poll" => params})
      html = conn |> html_response(200) |> Floki.parse_document!()

      assert [_] = Floki.find(html, "#poll-audience-open[checked]")
      assert [_] = Floki.find(html, "[name='poll[sensitive_answer]'][value=no][checked]")
      assert Floki.attribute(html, "#poll_open_retention_days", "value") == ["45"]
      assert Floki.attribute(html, "#poll_open_max_responses", "value") == ["x"]
      assert [_] = Floki.find(html, "#poll-reason-errors")
      assert [_] = Floki.find(html, "#poll-maximum-errors")
      assert Polls.list_project_polls(project.id, archived: false) == []
    end

    test "a draft changes its audience and back", %{conn: conn, project: project} do
      poll = date_poll!(project)
      conn1 = put_poll(conn, poll, form(%{}))
      assert redirected_to(conn1) == show(conn, poll)
      assert %{public_key: _} = Open.settings(poll)

      put_poll(conn, poll, form(%{"audience" => "invited"}))
      refute Open.settings(poll)
    end

    test "with contacts on the list the choice is locked", %{conn: conn, project: project} do
      poll = date_poll!(project)
      {:ok, 1} = Polls.add_participants(poll, [insert!(:contact, project_id: project.id).id])

      body = page(conn, Routes.poll_path(conn, :edit, project.id, poll.id))
      assert body =~ "Not possible because contacts are already on the list."

      conn = put_poll(conn, poll, form(%{}))
      assert flash(conn, :error)
      refute Open.settings(poll)
    end
  end

  describe "changing a running poll" do
    test "asks the question again and saves nothing without an answer", context do
      %{conn: conn, project: project} = context
      poll = running_poll!(project)

      body = page(conn, Routes.poll_path(conn, :edit, project.id, poll.id))
      assert body =~ "poll-audience-fixed"
      refute body =~ "poll[audience]"

      conn1 = put_poll(conn, poll, running_form(poll, %{"title" => "Clinic visit"}))
      html = conn1 |> html_response(200) |> Floki.parse_document!()
      assert [_] = Floki.find(html, "#poll-sensitive-again[role=alert]")
      # Once, above everything else in the form
      assert [_] = Floki.find(html, "#poll-form > #poll-sensitive")
      assert [_] = Floki.find(html, "#poll-sensitive")
      assert [] = Floki.find(html, "[name='poll[sensitive_answer]'][checked]")
      assert Floki.attribute(html, "[name='poll[title]']", "value") == ["Clinic visit"]
      assert Polls.get_poll(poll.id).title == "Next hike"
      assert Open.open?(poll)

      params = running_form(poll, %{"title" => "Long hike", "sensitive_answer" => "no"})
      assert redirected_to(put_poll(conn, poll, params)) == show(conn, poll)
      assert Polls.get_poll(poll.id).title == "Long hike"
      assert Open.open?(Polls.get_poll(poll.id))
    end

    test "does not ask when only the settings change", %{conn: conn, project: project} do
      poll = running_poll!(project)
      params = running_form(poll, %{"open" => %{"max_responses" => "20"}})
      assert redirected_to(put_poll(conn, poll, params)) == show(conn, poll)
      assert Open.settings(poll).max_responses == 20
    end

    test "cannot turn it into a poll for contacts", %{conn: conn, project: project} do
      poll = running_poll!(project)
      conn = put_poll(conn, poll, running_form(poll, %{"audience" => "invited"}))
      assert flash(conn, :error)
      assert Open.settings(poll)
    end

    test "after the end it is no longer edited", %{conn: conn, project: project} do
      poll = project |> running_poll!() |> set_end!(ago(60))
      assert conn |> get(Routes.poll_path(conn, :edit, project.id, poll.id)) |> redirected_to()
      refute page(conn, show(conn, poll)) =~ "/polls/#{poll.id}/edit"
    end
  end

  describe "the page of the poll" do
    test "a draft lists what is missing and is not opened", %{conn: conn, project: project} do
      poll = date_poll!(project)
      {:ok, settings} = Open.make_open(poll)

      html = conn |> page(show(conn, poll)) |> Floki.parse_document!()
      assert Floki.text(Floki.find(html, "#poll-missing")) =~ "The question about sensitive"

      assert [_] =
               Floki.find(
                 html,
                 "[data-test=poll-open][aria-disabled=true][aria-describedby=poll-missing]"
               )

      # The link would not work yet
      refute Floki.raw_html(html) =~ settings.public_key

      conn1 = post(conn, Routes.poll_path(conn, :open, project.id, poll.id))
      assert flash(conn1, :error) =~ "The page lists what is missing."
      assert Polls.get_poll(poll.id).state == :draft

      {:ok, _} = Open.answer_sensitive_question(poll, :no, nil)
      html = conn |> page(show(conn, poll)) |> Floki.parse_document!()
      assert [] = Floki.find(html, "#poll-missing")
      assert [] = Floki.find(html, "[data-test=poll-open][aria-disabled]")
      post(conn, Routes.poll_path(conn, :open, project.id, poll.id))
      assert Polls.get_poll(poll.id).state == :open
    end

    test "a running poll has the link, the answers and no address", context do
      %{conn: conn, project: project} = context
      poll = running_poll!(project)
      body = page(conn, show(conn, poll))
      assert body =~ "No answers yet. Pass on the link."
      assert body =~ Routes.public_open_poll_url(conn, :show, Open.settings(poll).public_key)

      respond!(poll, "Zoe & Max", %{"email" => "zoe@example.org", "wants_date" => "true"})
      conn1 = get(conn, show(conn, poll))
      body = html_response(conn1, 200)
      assert get_resp_header(conn1, "cache-control") == ["no-store"]
      assert body =~ "Zoe &amp; Max"
      refute body =~ "zoe@example.org"
      assert body =~ "Best date so far"
      refute body =~ "invitees"
    end

    test "what blocks a running poll is shown, the link without the button", context do
      %{conn: conn, project: project} = context
      poll = running_poll!(project)
      {:ok, _} = Open.answer_sensitive_question(poll, :unsure, nil)
      html = conn |> page(show(conn, poll)) |> Floki.parse_document!()
      assert Floki.text(Floki.find(html, "#poll-missing h2")) =~ "Nobody can answer"
      assert [_] = Floki.find(html, "#poll-link input[readonly]")
      assert [] = Floki.find(html, "[data-test=poll-link-copy]")
    end

    test "after the closing time it has ended, though it was not closed", context do
      %{conn: conn, project: project} = context
      poll = running_poll!(project)
      respond!(poll)
      poll = set_end!(poll, ago(60))

      html = conn |> page(show(conn, poll)) |> Floki.parse_document!()
      assert Floki.text(Floki.find(html, "#poll-state")) =~ "Ended"
      text = Floki.text(html)
      assert text =~ "Best date"
      refute text =~ "Best date so far"
      assert [] = Floki.find(html, "[data-test=poll-link-renew]")

      assert page(conn, Routes.poll_path(conn, :index, project.id)) =~ "Ended"
    end

    test "after the deletion date only the number is left", %{conn: conn, project: project} do
      poll = running_poll!(project)
      for n <- 1..5, do: respond!(poll, "Person #{n}")
      poll = set_end!(poll, ago(31 * 86_400))

      # The date counts, not whether the deletion has run
      for _ <- 1..2 do
        body = page(conn, show(conn, poll))
        assert body =~ "The answers have been deleted."
        refute body =~ "Person 1"
        refute body =~ "poll-export"
        Open.purge()
      end

      assert page(conn, show(conn, poll)) =~ "There were 5."
    end

    test "pages of 50, the newest first", %{conn: conn, project: project} do
      poll = running_poll!(project)
      for n <- 1..51, do: respond!(poll, "Person-#{n}.")

      body = page(conn, show(conn, poll))
      html = Floki.parse_document!(body)
      assert length(Floki.find(html, "#poll-open-people > li")) == 50
      assert body =~ "Page 1 of 2"

      for path <- ["?page=2", "?page=99"] do
        html = conn |> page(show(conn, poll) <> path) |> Floki.parse_document!()
        assert length(Floki.find(html, "#poll-open-people > li")) == 1
      end

      assert page(conn, show(conn, poll) <> "?page=-1") =~ "Page 1 of 2"
      assert page(conn, show(conn, poll) <> "?page[]=2") =~ "Page 1 of 2"
    end

    test "the preview draws the page in the language of the poll", context do
      %{conn: conn, project: project} = context
      poll = date_poll!(project, %{"language" => "de"})
      {:ok, _} = Open.make_open(poll)
      html = page(conn, Routes.poll_path(conn, :preview, project.id, poll.id))
      preview = html |> Floki.parse_document!() |> Floki.find("#poll-page-preview")
      assert Floki.text(preview) =~ "Wenn nötig"
      assert html =~ "This is what people with the link see."
    end

    test "nobody can be invited", %{conn: conn, project: project} do
      poll = running_poll!(project)
      contact = insert!(:contact, project_id: project.id)

      conn =
        post(conn, Routes.poll_path(conn, :add_participants, project.id, poll.id), %{
          "contact_ids" => [contact.id]
        })

      assert flash(conn, :error)
      assert Polls.get_poll_participants(poll) == []
    end
  end

  describe "a new link" do
    test "is asked for first and replaces the old one", %{conn: conn, project: project} do
      poll = running_poll!(project)
      old = Open.settings(poll).public_key
      path = Routes.poll_answers_path(conn, :confirm_link, project.id, poll.id)

      assert page(conn, path) =~ "The current link then no longer works."
      assert Open.settings(poll).public_key == old

      conn1 = post(conn, path)
      assert redirected_to(conn1) == show(conn, poll)
      new = Open.settings(poll).public_key
      refute new == old
    end

    test "not after the end", %{conn: conn, project: project} do
      poll = project |> running_poll!() |> set_end!(ago(60))
      old = Open.settings(poll).public_key
      path = Routes.poll_answers_path(conn, :confirm_link, project.id, poll.id)

      for method <- [:get, :post],
          do: assert(flash(dispatch(conn, @endpoint, method, path), :error))

      assert Open.settings(poll).public_key == old
    end
  end

  describe "deleting answers" do
    test "one, after asking, back on the same page", %{conn: conn, project: project} do
      poll = running_poll!(project)
      response = respond!(poll, "Zoe")
      respond!(poll, "Max")
      path = Routes.poll_answers_path(conn, :confirm_delete, project.id, poll.id, response.id)

      body = page(conn, path <> "?page=2")
      assert body =~ "Delete the answer of “Zoe”?"
      refute body =~ "poll-confirm-totals"
      assert length(Open.list_responses(poll)) == 2

      conn1 = post(conn, path, %{"page" => "2"})
      assert redirected_to(conn1) == show(conn, poll) <> "?page=2"
      assert ["Max"] = poll |> Open.list_responses() |> Enum.map(& &1.name)

      # A second click finds nothing
      assert flash(post(conn, path), :error) =~ "There is no such answer"
      assert flash(get(conn, path), :error) =~ "There is no such answer"
    end

    test "all of them; the chosen date stays", %{conn: conn, project: project} do
      poll = running_poll!(project)
      for name <- ["Zoe", "Max"], do: respond!(poll, name)
      {:ok, poll} = Polls.close_poll(poll, hd(poll.options).id)
      path = Routes.poll_answers_path(conn, :confirm_delete_all, project.id, poll.id)

      assert page(conn, path) =~ "Delete all 2 answers?"
      assert length(Open.list_responses(poll)) == 2

      assert flash(post(conn, path), :info) == "2 answers have been deleted."
      assert Open.list_responses(poll) == []
      assert Polls.get_poll(poll.id).chosen_option_id == poll.chosen_option_id
      assert flash(get(conn, path), :error) =~ "There is no such answer"
    end

    test "after the end the page says that others then see no numbers", context do
      %{conn: conn, project: project} = context
      poll = running_poll!(project, %{"show_totals" => "true"})
      [first | _] = for _ <- 1..6, do: respond!(poll)
      poll = set_end!(poll, ago(120))

      path = Routes.poll_answers_path(conn, :confirm_delete, project.id, poll.id, first.id)
      assert page(conn, path) =~ "poll-confirm-totals"
      post(conn, path)
      assert Open.public_totals(poll) == %{}
      # Now there is nothing left to say
      path = Routes.poll_answers_path(conn, :confirm_delete_all, project.id, poll.id)
      refute page(conn, path) =~ "poll-confirm-totals"
    end

    test "not through another poll or for a poll with invited people", context do
      %{conn: conn, project: project} = context
      poll = running_poll!(project)
      response = respond!(poll)
      other = running_poll!(project)
      path = Routes.poll_answers_path(conn, :confirm_delete, project.id, other.id, response.id)
      assert flash(post(conn, path), :error)
      assert [_] = Open.list_responses(poll)

      invited = date_poll!(project)
      path = Routes.poll_answers_path(conn, :confirm_delete_all, project.id, invited.id)
      assert_error_sent(404, fn -> get(conn, path) end)
    end

    test "also when open polls are switched off", %{conn: conn, project: project} do
      poll = running_poll!(project)
      respond!(poll)
      Application.put_env(:keila, Open, enabled: false)
      on_exit(fn -> Application.put_env(:keila, Open, enabled: true) end)

      assert page(conn, show(conn, poll)) =~ "A. B."
      post(conn, Routes.poll_answers_path(conn, :confirm_delete_all, project.id, poll.id))
      assert Open.list_responses(poll) == []
    end
  end

  describe "who may do what" do
    setup %{project: project} do
      poll = running_poll!(project)
      %{poll: poll, response: respond!(poll, "Zoe")}
    end

    defp manage_paths(conn, project, poll, response) do
      [
        Routes.poll_answers_path(conn, :confirm_link, project.id, poll.id),
        Routes.poll_answers_path(conn, :confirm_delete_all, project.id, poll.id),
        Routes.poll_answers_path(conn, :confirm_delete, project.id, poll.id, response.id)
      ]
    end

    test "only responsible members delete and change the link", context do
      %{conn: conn, project: project, poll: poll, response: response, user: user} = context
      key = Open.settings(poll).public_key

      for role <- [:reader, :helper, :editor] do
        as(role, project, user)

        for path <- manage_paths(conn, project, poll, response), method <- [:get, :post] do
          assert dispatch(conn, @endpoint, method, path).status == 403
        end

        # Readers see no names at all, as in other polls
        if role == :reader do
          assert get(conn, show(conn, poll)).status == 403
        else
          body = page(conn, show(conn, poll))
          assert body =~ "Zoe"
          refute body =~ "open_answers"
          refute body =~ "poll-link-renew"
        end
      end

      assert Open.settings(poll).public_key == key
      assert [_] = Open.list_responses(poll)
    end

    test "nobody from another project", context do
      %{poll: poll, response: response, project: project, other_user: other_user} = context
      {conn, own} = with_login_and_project(build_conn(), user: other_user)

      for path <- manage_paths(conn, own, poll, response), method <- [:get, :post] do
        assert_error_sent(404, fn -> dispatch(conn, @endpoint, method, path) end)
      end

      for path <- manage_paths(conn, project, poll, response) do
        assert_error_sent(404, fn -> post(conn, path) end)
      end

      assert [_] = Open.list_responses(poll)
    end

    test "a demo changes nothing", context do
      %{conn: conn, project: project, poll: poll, response: response} = context
      key = Open.settings(poll).public_key
      System.put_env("DEMO_MODE", "true")
      on_exit(fn -> System.delete_env("DEMO_MODE") end)

      assert page(conn, show(conn, poll)) =~ "In the demo, open polls can be viewed"
      for path <- manage_paths(conn, project, poll, response), do: post(conn, path)
      assert Open.settings(poll).public_key == key
      assert [_] = Open.list_responses(poll)
    end
  end

  describe "the list as a file" do
    test "says by when to delete it and has names, but no address", context do
      %{conn: conn, project: project} = context
      Keila.ExportHelpers.instance_exports("full")
      poll = running_poll!(project)
      respond!(poll, "=1+1", %{"email" => "zoe@example.org", "wants_date" => "true"})
      day = Keila.Polls.OpenTable.day(Open.delete_after(poll, Open.settings(poll)), poll)

      assert page(conn, show(conn, poll)) =~ "Delete this file by #{day}."

      path = Routes.poll_path(conn, :export, project.id, poll.id)
      csv = conn |> get(path, %{"purpose" => "proof"}) |> response(200)
      assert [first, header, person | _] = String.split(csv, "\r\n")
      assert first =~ "Delete this file by #{day}."
      assert header =~ "name,answered_at,"
      # A name is no formula
      assert person =~ ~r/^"?'=1\+1/
      refute csv =~ "zoe@example.org"
    end

    test "is refused after the deletion date", %{conn: conn, project: project} do
      Keila.ExportHelpers.instance_exports("full")
      poll = running_poll!(project)
      respond!(poll)
      poll = set_end!(poll, ago(31 * 86_400))
      path = Routes.poll_path(conn, :export, project.id, poll.id)
      conn = get(conn, path, %{"purpose" => "proof"})
      assert flash(conn, :error) =~ "The answers have been deleted"
    end
  end

  describe "elsewhere" do
    test "the list of polls and the start page count the answers", context do
      %{conn: conn, project: project} = context
      poll = running_poll!(project)
      for name <- ["Zoe", "Max"], do: respond!(poll, name)

      index = page(conn, Routes.poll_path(conn, :index, project.id))
      assert index =~ "Anyone with the link"
      assert index =~ "2 answers"
      refute index =~ "of 0 answered"

      news = Keila.ProjectHome.activity(project.id)
      assert Enum.any?(news, &(inspect(&1) =~ "Next hike"))
      refute inspect(news) =~ "Zoe"

      set_end!(poll, ago(31 * 86_400))
      refute page(conn, Routes.poll_path(conn, :index, project.id)) =~ "2 answers"
    end

    test "choosing the date says who gets an email", %{conn: conn, project: project} do
      poll = running_poll!(project)
      attrs = %{"email" => "zoe@example.org", "wants_date" => "true"}
      response = respond!(poll, "Zoe", attrs)
      respond!(poll, "Max", attrs)
      fix = &Routes.poll_path(conn, :fix, project.id, &1.id, option_id: hd(&1.options).id)

      refute page(conn, fix.(poll)) =~ "asked for the date"
      :ok = Open.confirm_email(poll, response.id)
      assert page(conn, fix.(poll)) =~ "1 person asked for the date"
      assert page(conn, show(conn, poll)) =~ "1 person asked for the date"

      without = open_poll!(project, %{"sender_id" => nil})
      assert page(conn, fix.(without)) =~ "This poll has no sender"
    end

    test "the event from the chosen date has nobody on its list", context do
      %{conn: conn, project: project} = context
      poll = running_poll!(project)
      respond!(poll, "Zoe")

      fix = Routes.poll_path(conn, :fix, project.id, poll.id, option_id: hd(poll.options).id)
      assert page(conn, fix) =~ "Zoe"

      {:ok, poll} = Polls.close_poll(poll, hd(poll.options).id)
      assert page(conn, show(conn, poll)) =~ "Nobody is signed up for it yet."
      post(conn, Routes.poll_path(conn, :create_event, project.id, poll.id))
      poll = Repo.reload!(poll)
      assert poll.event_id
      event = Keila.Events.get_event(poll.event_id)
      assert Keila.Events.get_event_participants(event) == []
    end
  end
end
