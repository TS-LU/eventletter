defmodule Keila.Tracking.RetentionTest do
  use Keila.DataCase

  alias Keila.Tracking
  alias Keila.Tracking.Retention

  @now ~U[2099-06-01 12:00:00Z]
  @old ~U[2099-01-10 09:00:00Z]
  @recent ~U[2099-05-20 09:00:00Z]

  setup do
    project = insert!(:project, group: insert!(:group))
    campaign = insert!(:mailings_campaign, project_id: project.id, sent_at: @old)

    %{project: project, campaign: campaign}
  end

  defp person(project, campaign, at) do
    contact = insert!(:contact, project_id: project.id)

    message =
      insert!(:message,
        project_id: project.id,
        campaign_id: campaign.id,
        contact_id: contact.id,
        sent_at: at,
        opened_at: at,
        clicked_at: at
      )

    link = Tracking.get_or_register_link("https://example.org/program", campaign.id)

    Repo.insert!(%Tracking.Click{
      link_id: link.id,
      message_id: message.id,
      inserted_at: at
    })

    for type <- [:open, :click, :subscribe] do
      Repo.insert!(%Tracking.Event{
        type: type,
        contact_id: contact.id,
        message_id: message.id,
        data: %{},
        inserted_at: at
      })
    end

    {contact, message}
  end

  test "old opens and clicks become sums", %{project: project, campaign: campaign} do
    {old_contact, old_message} = person(project, campaign, @old)
    {new_contact, new_message} = person(project, campaign, @recent)

    Retention.run(@now)

    assert %{opened_at: nil, clicked_at: nil, sent_at: @old} = Repo.reload!(old_message)
    assert %{opened_at: @recent, clicked_at: @recent} = Repo.reload!(new_message)

    assert [%{type: :subscribe}] = Tracking.get_contact_events(old_contact.id)
    assert length(Tracking.get_contact_events(new_contact.id)) == 3

    assert Repo.aggregate(Tracking.Click, :count) == 1
    assert [{"https://example.org/program", 2}] = Tracking.get_link_stats(campaign.id)
    assert Tracking.get_click_total(campaign.id) == 2

    assert %{open_count: 2, click_count: 2} = Keila.Mailings.get_campaign_stats(campaign.id)
    assert [%{opened: 2, clicked: 2}] = Keila.CampaignStats.rows([campaign])

    assert [%{opens: 1, clicks: 1}] = Retention.list_cleanups(project.id)
  end

  test "a second run changes nothing", %{project: project, campaign: campaign} do
    person(project, campaign, @old)

    Retention.run(@now)
    Retention.run(@now)

    assert %{open_count: 1, click_count: 1} = Keila.Mailings.get_campaign_stats(campaign.id)
    assert Tracking.get_click_total(campaign.id) == 1
    assert [_one] = Retention.list_cleanups(project.id)
  end

  test "a project can keep it longer or shorter", %{project: project, campaign: campaign} do
    {_contact, message} = person(project, campaign, @old)

    {:ok, _} = Keila.ProjectSettings.update(project.id, %{"tracking_retention_days" => "365"})
    Retention.run(@now)
    assert %{opened_at: @old} = Repo.reload!(message)

    {:ok, _} = Keila.ProjectSettings.update(project.id, %{"tracking_retention_days" => "7"})
    Retention.run(@now)
    assert %{opened_at: nil} = Repo.reload!(message)
  end

  test "the period has limits", %{project: project} do
    for days <- ["6", "366"] do
      assert {:error, _} =
               Keila.ProjectSettings.update(project.id, %{"tracking_retention_days" => days})
    end
  end

  test "works in blocks and writes one entry", %{project: project, campaign: campaign} do
    for _ <- 1..3, do: person(project, campaign, @old)

    Retention.run(@now, batch_size: 2)

    assert %{open_count: 3, click_count: 3} = Keila.Mailings.get_campaign_stats(campaign.id)
    assert Tracking.get_click_total(campaign.id) == 3
    assert Repo.aggregate(Tracking.Click, :count) == 0
    assert Repo.aggregate(Tracking.Event, :count) == 3
    assert [%{opens: 3, clicks: 3}] = Retention.list_cleanups(project.id)
  end

  test "removes nothing in the first day after the update", %{
    project: project,
    campaign: campaign
  } do
    start = Retention.starts_at()
    {_contact, message} = person(project, campaign, DateTime.add(start, -200, :day))

    Retention.run(DateTime.add(start, -1, :hour))
    assert Repo.reload!(message).opened_at
    assert Repo.aggregate(Tracking.Click, :count) == 1

    Retention.run(DateTime.add(start, 1, :hour))
    refute Repo.reload!(message).opened_at
  end

  test "a project that fails does not stop the others", %{project: broken} do
    project = insert!(:project, group: Repo.preload(broken, :group).group)
    campaign = insert!(:mailings_campaign, project_id: project.id, sent_at: @old)
    {:ok, settings} = Keila.ProjectSettings.update(broken.id, %{})

    # A period no date reaches back to. This project comes first.
    settings
    |> Ecto.Changeset.change(tracking_retention_days: 2_000_000_000)
    |> Repo.update!()

    {_contact, message} = person(project, campaign, @old)

    log = ExUnit.CaptureLog.capture_log(fn -> Retention.run(@now) end)

    assert log =~ "Retention of project #{broken.id} failed"
    refute Repo.reload!(message).opened_at
  end
end
