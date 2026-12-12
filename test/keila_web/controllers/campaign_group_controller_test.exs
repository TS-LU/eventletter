defmodule KeilaWeb.CampaignGroupControllerTest do
  use KeilaWeb.ConnCase

  alias Keila.CampaignGroups
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    {:ok, other} = Keila.Projects.create_project(insert!(:user).id, params(:project))
    %{conn: conn, project: project, other: other}
  end

  test "creates a group, chooses campaigns and filters the campaign list", %{
    conn: conn,
    project: project
  } do
    in_group = insert!(:mailings_campaign, project_id: project.id, subject: "Issue one")
    outside = insert!(:mailings_campaign, project_id: project.id, subject: "Other topic")

    assert Routes.campaign_group_path(conn, :index, project.id) ==
             "/projects/#{project.id}/dossiers"

    html = conn |> get(Routes.campaign_group_path(conn, :index, project.id)) |> html_response(200)
    assert html =~ ~s|id="campaign-groups-empty"|
    assert html =~ "No dossiers yet."

    conn1 =
      post(conn, Routes.campaign_group_path(conn, :create, project.id), %{
        "group" => %{"name" => "Newsletter"}
      })

    [group] = CampaignGroups.list_groups(project.id)
    assert redirected_to(conn1) == Routes.campaign_group_path(conn, :show, project.id, group.id)

    conn2 =
      put(conn, Routes.campaign_group_path(conn, :set_campaigns, project.id, group.id), %{
        "campaign_ids" => ["", in_group.id]
      })

    assert Phoenix.Flash.get(conn2.assigns.flash, :info) =~ "1 campaign"

    html = conn |> get(Routes.campaign_path(conn, :index, project.id)) |> html_response(200)
    assert html =~ ~s|id="campaign-group-filter"|
    assert html =~ "Issue one"
    assert html =~ outside.subject

    html =
      conn
      |> get(Routes.campaign_path(conn, :index, project.id, dossier: group.id))
      |> html_response(200)

    assert html =~ "Issue one"
    refute html =~ outside.subject
    assert html =~ ~s|data-campaign-groups|
    # The label of the dossier leads to the dossier.
    assert html =~
             ~s|href="#{Routes.campaign_group_path(conn, :show, project.id, group.id)}" class="el-dossier"|
  end

  test "a filter without campaigns does not show the first-campaign hint", %{
    conn: conn,
    project: project
  } do
    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Empty"})
    insert!(:mailings_campaign, project_id: project.id)

    html =
      conn
      |> get(Routes.campaign_path(conn, :index, project.id, dossier: group.id))
      |> html_response(200)

    assert html =~ ~s|id="campaign-group-empty"|
  end

  test "duplicate names show an error", %{conn: conn, project: project} do
    {:ok, _} = CampaignGroups.create_group(project.id, %{"name" => "Newsletter"})

    conn =
      post(conn, Routes.campaign_group_path(conn, :create, project.id), %{
        "group" => %{"name" => "newsletter"}
      })

    assert html_response(conn, 400) =~ "campaign-group-form"
  end

  test "renames and deletes a group, campaigns stay", %{conn: conn, project: project} do
    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Old"})
    campaign = insert!(:mailings_campaign, project_id: project.id)
    {:ok, 1} = CampaignGroups.set_campaigns(group, [campaign.id])

    html =
      conn
      |> get(Routes.campaign_group_path(conn, :show, project.id, group.id, tab: :settings))
      |> html_response(200)

    assert html =~ "What is in it stays"

    put(conn, Routes.campaign_group_path(conn, :update, project.id, group.id), %{
      "group" => %{"name" => "New"}
    })

    assert CampaignGroups.get_project_group(project.id, group.id).name == "New"

    conn = delete(conn, Routes.campaign_group_path(conn, :delete, project.id, group.id))
    assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "What was in it stays"
    assert Keila.Mailings.get_campaign(campaign.id)
  end

  test "groups and campaigns of another project cannot be used", %{
    conn: conn,
    project: project,
    other: other
  } do
    {:ok, foreign_group} = CampaignGroups.create_group(other.id, %{"name" => "Theirs"})
    {:ok, own_group} = CampaignGroups.create_group(project.id, %{"name" => "Mine"})
    foreign_campaign = insert!(:mailings_campaign, project_id: other.id)

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.campaign_group_path(conn, :show, project.id, foreign_group.id))
    end

    assert_raise KeilaWeb.NotFoundError, fn ->
      delete(conn, Routes.campaign_group_path(conn, :delete, project.id, foreign_group.id))
    end

    put(conn, Routes.campaign_group_path(conn, :set_campaigns, project.id, own_group.id), %{
      "campaign_ids" => [foreign_campaign.id]
    })

    assert CampaignGroups.campaign_ids(own_group) == []

    # A foreign group in the filter shows all own campaigns.
    html =
      conn
      |> get(Routes.campaign_path(conn, :index, project.id, dossier: foreign_group.id))
      |> html_response(200)

    refute html =~ "Theirs"
  end

  test "the group page shows sums, rates and SMTP bounces as not available", %{
    conn: conn,
    project: project
  } do
    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Newsletter"})

    html =
      conn
      |> get(Routes.campaign_group_path(conn, :show, project.id, group.id, tab: :statistics))
      |> html_response(200)

    assert html =~ ~s|id="group-stats-empty"|

    sender = insert!(:mailings_sender, project_id: project.id)
    sent_at = ~U[2026-11-15 10:00:00Z]

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        sent_at: sent_at,
        subject: "Issue one"
      )

    insert!(:message,
      campaign_id: campaign.id,
      project_id: project.id,
      sent_at: sent_at,
      opened_at: sent_at
    )

    insert!(:message, campaign_id: campaign.id, project_id: project.id, sent_at: sent_at)
    {:ok, 1} = CampaignGroups.set_campaigns(group, [campaign.id])

    html =
      conn
      |> get(Routes.campaign_group_path(conn, :show, project.id, group.id, tab: :statistics))
      |> html_response(200)

    assert html =~ ~s|id="campaign-stats-summary"|
    assert html =~ "50.0 %"
    assert html =~ "SMTP senders do not report them"
    assert html =~ ~s|id="campaign-stats-table"|
    assert html =~ "Issue one"
  end

  test "events and date polls are chosen, listed and shown in the timeline", %{
    conn: conn,
    project: project,
    other: other
  } do
    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Assembly"})
    {:ok, event} = Keila.Events.create_event(project.id, event_params("General assembly"))
    {:ok, theirs} = Keila.Events.create_event(other.id, event_params("Their meeting"))
    poll = insert_poll(project.id, "Which evening")
    their_poll = insert_poll(other.id, "Their evening")

    html =
      conn
      |> get(Routes.campaign_group_path(conn, :show, project.id, group.id))
      |> html_response(200)

    assert html =~ ~s|id="group-timeline-empty"|

    put(conn, Routes.campaign_group_path(conn, :set_events, project.id, group.id), %{
      "event_ids" => ["", event.id, theirs.id]
    })

    put(conn, Routes.campaign_group_path(conn, :set_polls, project.id, group.id), %{
      "poll_ids" => ["", poll.id, their_poll.id]
    })

    assert [%{title: "General assembly"}] = CampaignGroups.list_events(group)
    assert [%{title: "Which evening"}] = CampaignGroups.list_polls(group)

    for {tab, expected} <- [events: "General assembly", polls: "Which evening"] do
      html =
        conn
        |> get(Routes.campaign_group_path(conn, :show, project.id, group.id, tab: tab))
        |> html_response(200)

      assert html =~ expected
      refute html =~ "Their"
    end

    html =
      conn
      |> get(Routes.campaign_group_path(conn, :show, project.id, group.id))
      |> html_response(200)

    assert html =~ ~s|data-kind="event"|
    assert html =~ ~s|data-kind="poll_draft"|

    index =
      conn |> get(Routes.campaign_group_path(conn, :index, project.id)) |> html_response(200)

    assert index =~ "1 event"
    assert index =~ "1 date poll"
  end

  test "a deleted draft event is in the dossier again after restoring it", %{project: project} do
    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Assembly"})
    {:ok, event} = Keila.Events.create_event(project.id, event_params("General assembly"))
    {:ok, 1} = CampaignGroups.set_events(group, [event.id])

    :ok = Keila.Trash.put_event(event)
    Keila.Repo.delete!(event)
    assert CampaignGroups.list_events(group) == []

    [entry] = Keila.Trash.list(project.id).data
    {:ok, _} = Keila.Trash.restore(project.id, entry.id)

    assert [%{title: "General assembly"}] = CampaignGroups.list_events(group)
  end

  defp event_params(title),
    do: %{"title" => title, "starts_at" => ~U[2027-03-01 18:00:00Z], "time_zone" => "Etc/UTC"}

  defp insert_poll(project_id, title) do
    Keila.Repo.insert!(%Keila.Polls.Poll{project_id: project_id, title: title})
  end
end
