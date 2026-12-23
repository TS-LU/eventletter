defmodule KeilaWeb.CampaignPollBlocksTest do
  use KeilaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  alias Keila.Polls
  alias Keila.Polls.CampaignBlocks
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    campaign = insert!(:mailings_campaign, project_id: project.id, text_body: "Hello")
    %{conn: conn, project: project, campaign: campaign}
  end

  defp poll!(project, attrs \\ %{}) do
    params = %{
      "title" => "Summer party",
      "time_zone" => "Europe/Luxembourg",
      "language" => "en",
      "options" => [%{"starts_at" => "2031-06-01T10:00:00Z"}]
    }

    {:ok, poll} = Polls.create_poll(project.id, Map.merge(params, attrs))
    Polls.get_poll(poll.id)
  end

  defp editor(conn, project, campaign) do
    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, _html} = live(conn)
    lv
  end

  defp open_dialog(lv),
    do: lv |> element("[data-block-open=poll-block-dialog]") |> render_click()

  test "lists the polls of the project with their state", context do
    %{conn: conn, project: project, campaign: campaign} = context
    poll!(project)
    {:ok, _} = project |> poll!(%{"title" => "Board meeting"}) |> Polls.open_poll()
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    poll!(other, %{"title" => "Of somebody else"})

    lv = editor(conn, project, campaign)
    refute render(lv) =~ "Summer party"
    html = open_dialog(lv)
    assert html =~ "Summer party"
    assert html =~ "Board meeting"
    assert html =~ "Not running yet: start it before you send"
    assert html =~ "No button: invited people only"
    refute html =~ "Of somebody else"
  end

  test "says that an open poll gets a button", context do
    %{conn: conn, project: project, campaign: campaign} = context
    Keila.OpenPollsTestHelper.open_polls_ready!(project)
    Keila.OpenPollsTestHelper.open_poll!(project)

    html = open_dialog(editor(conn, project, campaign))
    assert html =~ "With a button to the answer page"
    refute html =~ "No button: invited people only"
  end

  test "says that there are no polls", %{conn: conn, project: project, campaign: campaign} do
    lv = editor(conn, project, campaign)
    assert open_dialog(lv) =~ "No running or drafted polls."
    assert has_element?(lv, "#poll-block-dialog a[target=_blank][href$='/polls/new']")
  end

  test "sends the block for the editor of the campaign", context do
    %{conn: conn, project: project, campaign: campaign} = context
    poll = poll!(project)
    lv = editor(conn, project, campaign)
    open_dialog(lv)
    lv |> element("#poll-block-language") |> render_change(%{"language" => "de"})
    lv |> element("button[phx-value-id='#{poll.id}']") |> render_click()

    type = campaign.settings.type
    assert_push_event(lv, "block-insert", %{block: block, message: message})
    assert %{type: ^type, content: content} = block
    assert message == "“Summer party” inserted."
    assert inspect(content) =~ "Terminvorschläge"
    assert [{%{title: "Summer party"}, %{}}] = CampaignBlocks.list(campaign)
  end

  test "a poll of another project cannot be inserted", context do
    %{conn: conn, project: project, campaign: campaign} = context
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    foreign = poll!(other)
    lv = editor(conn, project, campaign)

    for id <- [foreign.id, "nonsense", nil, %{}] do
      render_click(lv, "poll-block-insert", %{"id" => id})
    end

    refute_push_event(lv, "block-insert", %{}, 50)
    assert CampaignBlocks.list(campaign) == []
  end

  test "a role that may no longer edit cannot insert", context do
    %{conn: conn, project: project, campaign: campaign} = context
    poll = poll!(project)
    lv = editor(conn, project, campaign)
    [%{user: user}] = Keila.Roles.members(project)

    # Without the message that closes the page at once
    Keila.Repo.insert!(%Keila.Roles.ProjectRole{
      project_id: project.id,
      user_id: user.id,
      role: :helper
    })

    assert {:error, {:redirect, _}} =
             render_click(lv, "poll-block-insert", %{"id" => poll.id})

    assert CampaignBlocks.list(campaign) == []
  end

  test "the notes appear when the dialog opens and link to the poll", context do
    %{conn: conn, project: project, campaign: campaign} = context
    insert!(:contact, project_id: project.id)
    {:ok, poll} = project |> poll!() |> Polls.open_poll()
    CampaignBlocks.record(campaign.id, Polls.get_poll(poll.id))

    campaign =
      campaign
      |> Ecto.Changeset.change(
        text_body: "Hello\n\n### Summer party\n\nWhen?",
        sender_id: insert!(:mailings_sender, project_id: project.id).id
      )
      |> Keila.Repo.update!()

    lv = editor(conn, project, campaign)
    refute has_element?(lv, "#block-notes-send [data-test=block-notes]")

    {:ok, _} = Polls.close_poll(poll)
    render_hook(lv |> element("#block-notes-send"), "block-refresh", %{})

    note = lv |> element("#block-notes-send") |> render()
    assert note =~ "“Summer party” will take no more answers when this is sent."
    assert note =~ "/polls/#{poll.id}"
    # Nothing is locked
    render_click(lv, "review")
    assert has_element?(lv, "button[phx-click=send]:not([disabled])")

    # The block was deleted from the text
    lv |> element("#campaign") |> render_change(%{"campaign" => %{"text_body" => "Hello"}})
    refute has_element?(lv, "[data-test=block-notes]")
  end
end
