defmodule KeilaWeb.ProjectSearchControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  alias Keila.Events
  alias Keila.Polls
  alias Keila.ProjectSearch
  alias Keila.Roles

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, conn: conn, project: project, user: user, sender: sender}
  end

  defp event(context, title, attrs \\ %{}) do
    params =
      Map.merge(
        %{
          "title" => title,
          "starts_at" => ~U[2099-03-02 18:00:00Z],
          "time_zone" => "Europe/Luxembourg",
          "reply_mode" => "opt_in",
          "sender_id" => context.sender.id
        },
        attrs
      )

    {:ok, event} = Events.create_event(context.project.id, params)
    event
  end

  defp poll(context, title) do
    {:ok, poll} =
      Polls.create_poll(context.project.id, %{
        "kind" => "choice",
        "title" => title,
        "options" => [%{"label" => "Yellow submarine"}]
      })

    poll
  end

  defp campaign(context, subject, attrs \\ []) do
    insert!(
      :mailings_campaign,
      [project_id: context.project.id, sender_id: context.sender.id, subject: subject] ++ attrs
    )
  end

  defp titles(project_id, query) do
    result = ProjectSearch.search(project_id, query)

    for kind <- ProjectSearch.kinds(), item <- Map.get(result, kind, %{items: []}).items do
      Map.get(item, :title) || Map.get(item, :subject)
    end
  end

  defp search(conn, project, query),
    do: get(conn, Routes.project_search_path(conn, :index, project.id), q: query)

  defp page(conn, project, query),
    do: conn |> search(project, query) |> html_response(200) |> LazyHTML.from_document()

  defp count(page, selector), do: page |> LazyHTML.query(selector) |> Enum.count()
  defp links(page, selector), do: page |> LazyHTML.query(selector) |> LazyHTML.attribute("href")

  describe "what is found" do
    test "titles of events and polls, subjects of campaigns and places of events", context do
      event(context, "Summer meeting", %{"location" => "Town hall"})
      poll(context, "Date of the summer meeting")
      campaign(context, "Invitation to the summer meeting")
      campaign(context, "Something else")

      assert titles(context.project.id, "summer meeting") == [
               "Summer meeting",
               "Date of the summer meeting",
               "Invitation to the summer meeting"
             ]

      assert titles(context.project.id, "town hall") == ["Summer meeting"]
    end

    test "every word has to occur, in any order, also across title and place", context do
      event(context, "Summer meeting", %{"location" => "Town hall"})

      assert titles(context.project.id, "  hall   summer ") == ["Summer meeting"]
      assert titles(context.project.id, "summer cellar") == []
    end

    test "case and accents do not matter, in both directions", context do
      campaign(context, "Été à Élange")
      campaign(context, "Ete sans accent")

      assert Enum.sort(titles(context.project.id, "ete")) == ["Ete sans accent", "Été à Élange"]
      assert titles(context.project.id, "ÉLANGE") == ["Été à Élange"]
      assert Enum.sort(titles(context.project.id, "été")) == ["Ete sans accent", "Été à Élange"]
    end

    test "a title typed with separate accent marks, and ß as ss", context do
      decomposed = String.normalize("Fête à Élange", :nfd)
      campaign(context, decomposed)
      campaign(context, "Neues aus der Straße")

      assert titles(context.project.id, "fête elange") == [decomposed]
      assert titles(context.project.id, "strasse") == ["Neues aus der Straße"]
      assert titles(context.project.id, "STRAẞE") == ["Neues aus der Straße"]
      assert titles(context.project.id, "straße") == ["Neues aus der Straße"]
    end

    test "every accented letter is folded to its own base letter", context do
      accented = "àáâãäåçèéêëìíîïñòóôõöùúûüýÿąćęłńśźżčďěňřšťžůőű"
      plain = "aaaaaaceeeeiiiinooooouuuuyyacelnszzcdenrstzuou"

      lower = campaign(context, "lower " <> accented)
      upper = campaign(context, "upper " <> String.upcase(accented))

      for {campaign, word} <- [{lower, "lower"}, {upper, "upper"}] do
        assert titles(context.project.id, "#{word} #{plain}") == [campaign.subject]
        # The letters side by side, so a swapped pair would not match
        assert titles(context.project.id, word <> " " <> plain) == [campaign.subject]
      end
    end

    test "%, _ and \\ are searched for as written", context do
      campaign(context, "100% sure")
      campaign(context, "1000 sure")
      campaign(context, "file_name")
      campaign(context, "filename")
      campaign(context, "back\\slash")

      assert titles(context.project.id, "100%") == ["100% sure"]
      assert titles(context.project.id, "e_n") == ["file_name"]
      assert titles(context.project.id, "k\\s") == ["back\\slash"]
      assert titles(context.project.id, "%%") == []
    end

    test "nothing of another project", context do
      {:ok, other} = Keila.Projects.create_project(context.user.id, %{name: "Other"})

      event(context, "Own meeting")
      campaign(%{context | project: other}, "Foreign meeting")

      assert titles(context.project.id, "meeting") == ["Own meeting"]
      assert titles(other.id, "meeting") == ["Foreign meeting"]
    end

    test "nothing from the trash", context do
      event = event(context, "Trashed meeting")
      poll = poll(context, "Trashed poll meeting")
      campaign = campaign(context, "Trashed campaign meeting")

      assert length(titles(context.project.id, "trashed")) == 3

      :ok = Events.delete_event(event) |> then(fn {:ok, _} -> :ok end)
      :ok = Polls.delete_poll(poll)
      Keila.Mailings.delete_project_campaigns(context.project.id, [campaign.id])

      assert titles(context.project.id, "trashed") == []
    end

    test "no options of polls, no people and no descriptions", context do
      contact =
        insert!(:contact,
          project_id: context.project.id,
          first_name: "Zebulon",
          email: "zebulon@example.org"
        )

      poll = poll(context, "Colour")
      {:ok, 1} = Polls.add_participants(poll, [contact.id])
      event(context, "Meeting", %{"description" => "Bring the xylophone"})

      assert titles(context.project.id, "submarine") == []
      assert titles(context.project.id, "zebulon") == []
      assert titles(context.project.id, "xylophone") == []
    end

    test "events: the next one first, then the past ones, the latest on top", context do
      event(context, "Meeting later", %{"starts_at" => ~U[2099-05-01 18:00:00Z]})
      event(context, "Meeting long ago", %{"starts_at" => ~U[2001-01-01 18:00:00Z]})
      event(context, "Meeting soon", %{"starts_at" => ~U[2099-01-01 18:00:00Z]})
      event(context, "Meeting recently", %{"starts_at" => ~U[2020-01-01 18:00:00Z]})

      assert titles(context.project.id, "meeting") == [
               "Meeting soon",
               "Meeting later",
               "Meeting recently",
               "Meeting long ago"
             ]
    end

    test "campaigns: the newest first, by sending, plan or last change", context do
      campaign(context, "News sent long ago", sent_at: ~U[2001-01-01 10:00:00Z])
      campaign(context, "News planned", scheduled_for: ~U[2099-01-01 10:00:00Z])
      campaign(context, "News draft")

      assert titles(context.project.id, "news") == [
               "News planned",
               "News draft",
               "News sent long ago"
             ]
    end

    test "at most twenty of a kind, and it says that there are more", context do
      for number <- 1..21, do: campaign(context, "Newsletter #{number}")
      for number <- 1..20, do: event(context, "Newsletter evening #{number}")

      result = ProjectSearch.search(context.project.id, "newsletter")

      assert %{more?: true, items: campaigns} = result.campaigns
      assert length(campaigns) == 20
      assert %{more?: false, items: events} = result.events
      assert length(events) == 20

      page = page(context.conn, context.project, "newsletter")
      assert LazyHTML.text(LazyHTML.query(page, "h2#search-campaigns")) =~ "(20+)"
      assert LazyHTML.text(LazyHTML.query(page, "h2#search-events")) =~ "(20)"
      assert count(page, "[data-test=search-more]") == 1

      assert links(page, "[data-test=search-more] a") == [
               Routes.campaign_path(context.conn, :index, context.project.id)
             ]
    end
  end

  describe "the page" do
    test "is in the menu above the dossiers", %{conn: conn, project: project} do
      html =
        conn |> get(Routes.project_path(conn, :show, project.id)) |> html_response(200)

      search = Routes.project_search_path(conn, :index, project.id)
      dossiers = Routes.campaign_group_path(conn, :index, project.id)

      {search_at, _} = :binary.match(html, ~s(href="#{search}"))
      {dossiers_at, _} = :binary.match(html, ~s(href="#{dossiers}"))
      assert search_at < dossiers_at
    end

    test "without a query only the field", %{conn: conn, project: project} do
      page =
        conn |> get(Routes.project_search_path(conn, :index, project.id)) |> html_response(200)

      page = LazyHTML.from_document(page)

      assert count(page, "form[role=search] input[type=search][autofocus]") == 1
      assert count(page, "[data-test=search-nothing]") == 0
      assert count(page, "[data-test=search-short]") == 0
    end

    test "asks for a second character", context do
      campaign(context, "A letter")
      page = page(context.conn, context.project, " a ")

      assert count(page, "[data-test=search-short]") == 1
      assert count(page, "[data-test=search-nothing]") == 0
      assert count(page, "[data-test=search-campaigns]") == 0
      assert count(page, "input[aria-describedby='search-short search-hint']") == 1
      assert count(page, "input[autofocus]") == 0
    end

    test "says that nothing was found and keeps the query", %{conn: conn, project: project} do
      page = page(conn, project, "<b>nowhere</b>")

      assert LazyHTML.text(LazyHTML.query(page, "[data-test=search-nothing]")) =~
               "<b>nowhere</b>"

      assert count(page, "main b, [data-test=search-nothing] b") == 0

      assert LazyHTML.attribute(LazyHTML.query(page, "input[name=q]"), "value") ==
               ["<b>nowhere</b>"]
    end

    test "takes anything as a query", %{conn: conn, project: project} do
      path = Routes.project_search_path(conn, :index, project.id)

      for query <- ["?q[]=a", "?q[a]=b", "?q=%00%00", "?q=" <> String.duplicate("a", 500)] do
        assert conn |> get(path <> query) |> html_response(200)
      end

      assert ProjectSearch.clean(" a \t\n b\u0000c ") == "a b c"
      assert String.length(ProjectSearch.clean(String.duplicate("é", 500))) == 100
    end

    test "needs a sign-in and membership", %{project: project} do
      path = Routes.project_search_path(build_conn(), :index, project.id) <> "?q=meeting"
      assert build_conn() |> get(path) |> redirected_to(302) =~ "/auth/login"

      stranger = insert!(:activated_user)
      conn = with_login(build_conn(), user: stranger)
      assert_error_sent 404, fn -> get(conn, path) end
    end
  end

  describe "by role" do
    setup context do
      event = event(context, "Meeting")
      poll = poll(context, "Meeting poll")
      draft = campaign(context, "Meeting draft")
      sent = campaign(context, "Meeting sent", sent_at: ~U[2020-01-01 10:00:00Z])

      {:ok, event: event, poll: poll, draft: draft, sent: sent}
    end

    # Gives the signed-in user this role. Another member stays responsible.
    defp as(:responsible, _context), do: :ok

    defp as(role, %{project: project, user: user}) do
      other = insert!(:activated_user)
      :ok = Roles.add_member(project, other.email, :responsible)
      :ok = Roles.set_role(project, user.id, role)
    end

    for {role, opens} <- [
          responsible: [:event, :poll, :draft, :sent],
          editor: [:event, :poll, :draft, :sent],
          helper: [:event, :poll, :sent],
          reader: [:sent]
        ] do
      test "#{role}: finds everything, links only to pages of the role", context do
        %{conn: conn, project: project} = context
        as(unquote(role), context)
        page = page(conn, project, "meeting")

        assert count(page, "[data-test=search-events] li") == 1
        assert count(page, "[data-test=search-polls] li") == 1
        assert count(page, "[data-test=search-campaigns] li") == 2

        paths = %{
          event: Routes.event_path(conn, :show, project.id, context.event.id),
          poll: Routes.poll_path(conn, :show, project.id, context.poll.id),
          draft: Routes.campaign_path(conn, :edit, project.id, context.draft.id),
          sent: Routes.campaign_path(conn, :stats, project.id, context.sent.id)
        }

        linked = links(page, "[data-test^=search-] li a")

        assert Enum.sort(linked) ==
                 unquote(opens) |> Enum.map(&Map.fetch!(paths, &1)) |> Enum.sort()

        for path <- linked, do: assert(conn |> get(path) |> response(200))
      end
    end
  end
end
