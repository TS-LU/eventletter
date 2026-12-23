defmodule KeilaWeb.CampaignEventBlocksTest do
  use KeilaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest
  import Keila.EventsTestHelper

  alias Keila.Events
  alias Keila.Events.CampaignBlocks
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    campaign = insert!(:mailings_campaign, project_id: project.id, text_body: "Hello")
    %{conn: conn, project: project, campaign: campaign}
  end

  defp event!(project, attrs \\ %{}) do
    params = %{
      "title" => "Autumn walk",
      "starts_at" => "2031-06-01T10:00:00Z",
      "location" => "Town hall",
      "language" => "en"
    }

    {:ok, event} = Events.create_event(project.id, Map.merge(params, attrs))
    event
  end

  defp editor(conn, project, campaign) do
    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, _html} = live(conn)
    lv
  end

  test "lists the next events with what their block has", context do
    %{conn: conn, project: project, campaign: campaign} = context
    event!(project)
    event!(project, %{"title" => "Concert", "external_url" => "https://example.org"})
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    event!(other, %{"title" => "Of somebody else"})

    lv = editor(conn, project, campaign)
    refute render(lv) =~ "Autumn walk"
    html = lv |> element("[data-block-open=event-block-dialog]") |> render_click()
    assert html =~ "Autumn walk"
    assert html =~ "No button: still a draft"
    assert html =~ "With button “More information”"
    refute html =~ "Of somebody else"
    refute html =~ "The next 50 events."
  end

  test "says that there are no events", %{conn: conn, project: project, campaign: campaign} do
    lv = editor(conn, project, campaign)
    html = lv |> element("[data-block-open=event-block-dialog]") |> render_click()
    assert html =~ "No upcoming events."
    assert has_element?(lv, "dialog a[target=_blank][href$='/events/new']")
  end

  test "sends the block for the editor of the campaign", context do
    %{conn: conn, project: project, campaign: campaign} = context
    event = event!(project)
    lv = editor(conn, project, campaign)
    lv |> element("[data-block-open=event-block-dialog]") |> render_click()
    lv |> element("#event-block-language") |> render_change(%{"language" => "de"})
    lv |> element("button[phx-value-id='#{event.id}']") |> render_click()

    type = campaign.settings.type
    assert_push_event(lv, "block-insert", %{block: block, message: message})
    assert %{type: ^type, content: content} = block
    assert message == "“Autumn walk” inserted."
    assert inspect(content) =~ "Sonntag"
    assert [{%{button: :none}, %{}}] = CampaignBlocks.list(campaign)
  end

  test "an event of another project cannot be inserted", context do
    %{conn: conn, project: project, campaign: campaign} = context
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    foreign = event!(other)
    lv = editor(conn, project, campaign)

    for id <- [foreign.id, "nonsense", nil, %{}] do
      render_click(lv, "event-block-insert", %{"id" => id})
    end

    refute_push_event(lv, "block-insert", %{}, 50)
    assert CampaignBlocks.list(campaign) == []
  end

  test "a role that may no longer edit cannot insert", context do
    %{conn: conn, project: project, campaign: campaign} = context
    event = event!(project)
    lv = editor(conn, project, campaign)
    [%{user: user}] = Keila.Roles.members(project)

    # Without the message that closes the page at once
    Keila.Repo.insert!(%Keila.Roles.ProjectRole{
      project_id: project.id,
      user_id: user.id,
      role: :helper
    })

    assert {:error, {:redirect, _}} =
             render_click(lv, "event-block-insert", %{"id" => event.id})

    assert CampaignBlocks.list(campaign) == []
  end

  test "an editor cannot insert into a scheduled campaign", context do
    %{conn: conn, project: project, campaign: campaign} = context
    event = event!(project)
    [%{user: user}] = Keila.Roles.members(project)

    Keila.Repo.insert!(%Keila.Roles.ProjectRole{
      project_id: project.id,
      user_id: user.id,
      role: :editor
    })

    lv = editor(conn, project, campaign)

    campaign
    |> Ecto.Changeset.change(scheduled_for: ~U[2031-01-01 10:00:00Z])
    |> Keila.Repo.update!()

    render_click(lv, "event-block-insert", %{"id" => event.id})
    refute_push_event(lv, "block-insert", %{}, 50)
    assert CampaignBlocks.list(campaign) == []
  end

  describe "the notes before sending" do
    setup %{project: project, campaign: campaign} do
      insert!(:contact, project_id: project.id)
      event = event!(project)
      CampaignBlocks.record(campaign.id, event, CampaignBlocks.button(event))

      campaign =
        campaign
        |> Ecto.Changeset.change(text_body: "Hello\n\n### Autumn walk\n\nSunday")
        |> Keila.Repo.update!()

      %{campaign: campaign, event: event}
    end

    test "appear when the dialog opens and link to the event", context do
      %{conn: conn, project: project, campaign: campaign, event: event} = context
      sender = insert!(:mailings_sender, project_id: project.id)
      campaign |> Ecto.Changeset.change(sender_id: sender.id) |> Keila.Repo.update!()
      lv = editor(conn, project, campaign)
      refute has_element?(lv, "#block-notes-send [data-test=block-notes]")

      {:ok, _} = Events.update_event(event, %{"location" => "Church"}, :system)
      render_hook(lv |> element("#block-notes-send"), "block-refresh", %{})

      note = lv |> element("#block-notes-send") |> render()
      assert note =~ "“Autumn walk” was changed after it was inserted. Now: "
      assert note =~ "Church."
      assert note =~ "/events/#{event.id}"
      # Nothing is locked
      render_click(lv, "review")
      assert has_element?(lv, "button[phx-click=send]:not([disabled])")

      # The block was deleted from the text
      lv |> element("#campaign") |> render_change(%{"campaign" => %{"text_body" => "Hello"}})
      refute has_element?(lv, "[data-test=block-notes]")
    end

    test "the schedule dialog knows from when a note applies", context do
      %{conn: conn, project: project, campaign: campaign} = context
      lv = editor(conn, project, campaign)
      started = "#block-notes-schedule [data-reason=started][data-from='2031-06-01T10:00:00Z']"
      assert has_element?(lv, started <> "[hidden]")

      campaign
      |> Ecto.Changeset.change(scheduled_for: ~U[2031-06-02 10:00:00Z])
      |> Keila.Repo.update!()

      lv = editor(conn, project, campaign)
      assert has_element?(lv, started <> ":not([hidden])")
      assert lv |> element(started) |> render() =~ "will have started when this is sent."
    end
  end

  test "a public event without the data for privacy has no button", %{project: project} do
    {event, _} = published_event!(project, 1, %{"visibility" => "public"})
    assert CampaignBlocks.button(event) == {:none, :closed}
  end
end
