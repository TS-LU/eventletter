defmodule KeilaWeb.CampaignSegmentChangeTest do
  use KeilaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  alias Keila.{Contacts, Mailings, Repo}
  alias Keila.Mailings.Message

  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    {:ok, segment} = Contacts.create_segment(project.id, %{"name" => "Board", "filter" => %{}})
    insert!(:contact, project_id: project.id)

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        segment_id: segment.id,
        text_body: "Hello",
        settings: %{type: :markdown}
      )

    %{conn: conn, project: project, segment: segment, campaign: campaign}
  end

  # The deletion is refused in the app; these tests remove the row directly.
  test "an open editor does not send to everyone once the segment is deleted", context do
    %{conn: conn, project: project, segment: segment, campaign: campaign} = context
    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, _html} = live(conn)

    Repo.delete!(segment)
    render_hook(lv, "send", %{})

    assert Repo.aggregate(Message, :count) == 0
    assert is_nil(Mailings.get_campaign(campaign.id).sent_at)
  end

  test "delivery stops when the segment changed after the check", context do
    %{project: project, segment: segment, campaign: campaign} = context
    Repo.delete!(segment)

    assert {:error, :segment_changed} = Mailings.deliver_campaign(campaign.id, segment.id)
    assert Repo.aggregate(Message, :count) == 0
  end
end
