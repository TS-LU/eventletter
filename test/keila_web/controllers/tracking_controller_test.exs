defmodule KeilaWeb.TrackingControllerTest do
  use KeilaWeb.ConnCase
  alias Keila.Tracking
  alias Keila.Tracking.Link

  @url "https://example.com/?query=foo&bar=#foobar"
  @moduletag :tracking_controller

  setup do
    group = insert!(:group)
    project = insert!(:project, group: group)
    %{project: project}
  end

  test "an old image link leads on and records nothing", %{conn: conn, project: project} do
    campaign = insert!(:mailings_campaign, project: project)
    message = insert!(:message, project: project, campaign: campaign)

    assert link = %Link{} = Tracking.register_link(@url, campaign.id)
    assert link == Tracking.get_or_register_link(@url, campaign.id)
    assert link.url == @url

    path =
      Tracking.get_tracking_path(conn, :open, %{
        campaign_id: campaign.id,
        message_id: message.id,
        url: @url
      })

    conn =
      build_conn()
      |> put_req_header(
        "user-agent",
        "Mozilla/5.0 (X11; Ubuntu; Linux x86_64; rv:107.0) Gecko/20100101 Firefox/107.0"
      )
      |> get(path)

    assert conn.status == 302

    updated_message = Keila.Repo.get(Keila.Mailings.Message, message.id)
    assert is_nil(updated_message.opened_at)
    assert is_nil(updated_message.clicked_at)
  end

  test "an old link leads on and records nothing", %{conn: conn, project: project} do
    campaign = insert!(:mailings_campaign, project: project)
    message = insert!(:message, project: project, campaign: campaign)

    assert link = %Link{} = Tracking.register_link(@url, campaign.id)
    assert link == Tracking.get_or_register_link(@url, campaign.id)
    assert link.url == @url

    path =
      Tracking.get_tracking_path(conn, :click, %{
        campaign_id: campaign.id,
        message_id: message.id,
        url: @url
      })

    conn = get(conn, path)
    assert conn.status == 302

    updated_message = Keila.Repo.get(Keila.Mailings.Message, message.id)
    assert is_nil(updated_message.opened_at)
    assert is_nil(updated_message.clicked_at)
    assert Keila.Repo.aggregate(Keila.Tracking.Click, :count) == 0
  end
end
