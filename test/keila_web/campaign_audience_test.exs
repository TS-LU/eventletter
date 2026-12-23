defmodule KeilaWeb.CampaignAudienceTest do
  use KeilaWeb.ConnCase, async: true

  alias Keila.Mailings.{CampaignAudience, Message}
  alias Keila.Repo
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)

    segment =
      insert!(:contacts_segment,
        project_id: project.id,
        name: "Klubs",
        filter: %{"data.type" => "club"}
      )

    for i <- 1..3,
        do:
          insert!(:contact,
            project_id: project.id,
            data: %{"type" => "club"},
            email: "c#{i}@example.org"
          )

    insert!(:contact, project_id: project.id, data: %{"type" => "club"}, status: :unsubscribed)
    insert!(:contact, project_id: project.id, data: %{"type" => "member"})

    %{conn: conn, project: project, segment: segment}
  end

  test "unsent campaigns count active contacts of the segment", %{
    project: project,
    segment: segment
  } do
    campaign = insert!(:mailings_campaign, project_id: project.id, segment_id: segment.id)
    assert %{segment_name: "Klubs", count: 3} = CampaignAudience.get(campaign)

    campaign = insert!(:mailings_campaign, project_id: project.id)
    assert %{segment_name: nil, count: 4} = CampaignAudience.get(campaign)
  end

  test "sent campaigns count their messages", %{project: project, segment: segment} do
    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        segment_id: segment.id,
        sent_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    Repo.insert!(%Message{project_id: project.id, campaign_id: campaign.id, status: :sent})
    assert %{segment_name: "Klubs", count: 1} = CampaignAudience.get(campaign)
  end

  test "the campaign list shows segment and recipients", %{
    conn: conn,
    project: project,
    segment: segment
  } do
    insert!(:mailings_campaign, project_id: project.id, segment_id: segment.id)
    body = conn |> get(Routes.campaign_path(conn, :index, project.id)) |> html_response(200)
    assert body =~ "data-campaign-audience"
    assert body =~ "Klubs · currently 3 recipients"
  end

  test "the breakdown counts every contact of the group once", %{
    project: project,
    segment: segment
  } do
    insert!(:contact,
      project_id: project.id,
      data: %{"type" => "club", "registration_only" => "yes"},
      status: :unreachable
    )

    assert %{count: 3, unsubscribed: 1, unreachable: 0, registrants: 1, digest: digest} =
             CampaignAudience.breakdown(project.id, segment)

    assert %{count: 4, registrants: 1, digest: all} =
             CampaignAudience.breakdown(project.id, nil)

    refute digest == all
  end
end
