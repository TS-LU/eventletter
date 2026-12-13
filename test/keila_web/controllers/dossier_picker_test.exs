defmodule KeilaWeb.DossierPickerTest do
  use KeilaWeb.ConnCase
  import Phoenix.LiveViewTest

  alias Keila.{CampaignGroups, Events, Polls}

  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    {:ok, dossier} = CampaignGroups.create_group(project.id, %{name: "Summer party"})
    {:ok, other_project} = Keila.Projects.create_project(user.id, params(:project))
    {:ok, foreign} = CampaignGroups.create_group(other_project.id, %{name: "Foreign"})

    %{conn: conn, project: project, other: other_project, dossier: dossier, foreign: foreign}
  end

  test "a new event is filed in the chosen and in a new dossier", %{
    conn: conn,
    project: project,
    dossier: dossier,
    foreign: foreign
  } do
    html = conn |> get(Routes.event_path(conn, :new, project.id)) |> html_response(200)
    assert html =~ ~s|name="dossiers[ids][]"|
    assert html =~ "Summer party"
    refute html =~ "Foreign"

    conn =
      post(conn, Routes.event_path(conn, :create, project.id), %{
        "event" => %{"title" => "Party", "starts_at_local" => "2030-06-01T18:00"},
        "dossiers" => %{
          "present" => "true",
          "ids" => [dossier.id, foreign.id],
          "new" => " Choir "
        }
      })

    assert redirected_to(conn)
    [event] = Events.get_project_events(project.id)

    names = for g <- CampaignGroups.list_groups(project.id), do: {g.name, g.id}
    assert [{"Choir", choir}, {"Summer party", _}] = names

    assert Enum.sort(CampaignGroups.group_ids_of(:event, event.id)) ==
             Enum.sort([dossier.id, choir])

    assert CampaignGroups.list_events(foreign) == []
  end

  test "saving replaces the dossiers, an existing name is used again", %{
    project: project,
    dossier: dossier
  } do
    {:ok, event} =
      Events.create_event(project.id, %{"title" => "Meeting", "starts_at" => DateTime.utc_now()})

    :ok =
      CampaignGroups.file_item(project.id, :event, event.id, %{
        "present" => "true",
        "new" => "summer PARTY"
      })

    assert CampaignGroups.group_ids_of(:event, event.id) == [dossier.id]
    assert [_] = CampaignGroups.list_groups(project.id)

    # A request without the field leaves the dossiers alone
    :ok = CampaignGroups.file_item(project.id, :event, event.id, nil)
    assert CampaignGroups.group_ids_of(:event, event.id) == [dossier.id]

    :ok = CampaignGroups.file_item(project.id, :event, event.id, %{"present" => "true"})
    assert CampaignGroups.group_ids_of(:event, event.id) == []
  end

  test "a refused name keeps the chosen dossiers", %{project: project, dossier: dossier} do
    {:ok, event} =
      Events.create_event(project.id, %{"title" => "Meeting", "starts_at" => DateTime.utc_now()})

    params = %{"present" => "true", "ids" => [dossier.id], "new" => String.duplicate("a", 200)}

    assert {:error, _} = CampaignGroups.file_item(project.id, :event, event.id, params)
    assert CampaignGroups.group_ids_of(:event, event.id) == [dossier.id]
  end

  test "new email, assistant and date poll offer the dossiers and store them", %{
    conn: conn,
    project: project,
    dossier: dossier
  } do
    for path <- [
          Routes.campaign_path(conn, :new, project.id),
          Routes.campaign_assistant_path(conn, :new, project.id),
          Routes.event_assistant_path(conn, :new, project.id),
          Routes.poll_path(conn, :new, project.id)
        ] do
      assert conn |> get(path) |> html_response(200) =~ ~s|value="#{dossier.id}"|, path
    end

    post(conn, Routes.campaign_assistant_path(conn, :create, project.id), %{
      "campaign" => %{"subject" => "News", "kind" => "markdown"},
      "dossiers" => %{"present" => "true", "ids" => [dossier.id]}
    })

    assert [_] = CampaignGroups.list_campaigns(dossier)
  end

  test "the settings of the email editor store the choice", %{
    conn: conn,
    project: project,
    dossier: dossier
  } do
    campaign = insert!(:mailings_campaign, project_id: project.id)
    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, _html} = live(conn)

    html =
      lv
      |> form("#campaign-settings", %{"dossiers" => %{"ids" => [dossier.id], "new" => "Choir"}})
      |> render_submit()

    assert [_, _] = CampaignGroups.group_ids_of(:campaign, campaign.id)
    assert html =~ "Choir"

    lv
    |> form("#campaign-settings", %{"dossiers" => %{"ids" => [dossier.id], "new" => ""}})
    |> render_submit()

    assert CampaignGroups.group_ids_of(:campaign, campaign.id) == [dossier.id]
  end

  test "editing an event and a date poll changes their dossiers", %{
    conn: conn,
    project: project,
    dossier: dossier
  } do
    {:ok, event} =
      Events.create_event(project.id, %{"title" => "Meeting", "starts_at" => DateTime.utc_now()})

    put(conn, Routes.event_path(conn, :update, project.id, event.id), %{
      "event" => %{"title" => "Meeting"},
      "dossiers" => %{"present" => "true", "ids" => [dossier.id]}
    })

    assert CampaignGroups.group_ids_of(:event, event.id) == [dossier.id]

    params = %{
      "title" => "When?",
      "time_zone" => "Europe/Luxembourg",
      "options" => %{"0" => %{"starts_at" => "2030-06-01T18:00"}}
    }

    post(conn, Routes.poll_path(conn, :create, project.id), %{
      "poll" => params,
      "dossiers" => %{"present" => "true", "ids" => [dossier.id]}
    })

    assert [poll] = Polls.list_project_polls(project.id)
    assert CampaignGroups.group_ids_of(:poll, poll.id) == [dossier.id]

    put(conn, Routes.poll_path(conn, :update, project.id, poll.id), %{
      "poll" => %{"title" => "When then?"},
      "dossiers" => %{"present" => "true"}
    })

    assert CampaignGroups.group_ids_of(:poll, poll.id) == []
  end

  test "an item of another project is not filed", %{project: project, other: other, dossier: d} do
    {:ok, event} =
      Events.create_event(other.id, %{"title" => "Theirs", "starts_at" => DateTime.utc_now()})

    params = %{"present" => "true", "ids" => [d.id], "new" => "Never"}

    assert :ok = CampaignGroups.file_item(project.id, :event, event.id, params)
    assert CampaignGroups.group_ids_of(:event, event.id) == []
    assert [_] = CampaignGroups.list_groups(project.id)
  end
end
