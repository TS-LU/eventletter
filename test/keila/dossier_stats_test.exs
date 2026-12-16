defmodule Keila.DossierStatsTest do
  use Keila.DataCase

  alias Keila.CampaignGroups
  alias Keila.CampaignStats
  alias Keila.DossierStats
  alias Keila.Repo

  @sent_at ~U[2026-11-01 10:00:00Z]

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "Assembly"})
    %{project: project, group: group}
  end

  defp message(campaign, project, attrs) do
    insert!(
      :message,
      [campaign_id: campaign.id, project_id: project.id, sent_at: @sent_at] ++ attrs
    )
  end

  test "the first seven days add up", %{project: project} do
    campaign = insert!(:mailings_campaign, project_id: project.id, sent_at: @sent_at)
    message(campaign, project, opened_at: DateTime.add(@sent_at, 3600, :second))
    message(campaign, project, opened_at: DateTime.add(@sent_at, 2 * 86_400 + 60, :second))
    message(campaign, project, opened_at: DateTime.add(@sent_at, 30 * 86_400, :second))
    message(campaign, project, [])

    days = [campaign] |> CampaignStats.rows() |> DossierStats.first_week()

    assert Enum.map(days, & &1.opened) == [25.0, 25.0, 50.0, 50.0, 50.0, 50.0, 50.0]
    assert Enum.map(days, & &1.day) == Enum.to_list(1..7)
  end

  test "clicks per link count the emails once", %{project: project} do
    campaign = insert!(:mailings_campaign, project_id: project.id, sent_at: @sent_at)
    # A click also sets the time of the click on the message
    first = message(campaign, project, clicked_at: DateTime.add(@sent_at, 3600, :second))
    message(campaign, project, [])

    link =
      Repo.insert!(%Keila.Tracking.Link{url: "https://example.org/a", campaign_id: campaign.id})

    for _ <- 1..3 do
      Repo.insert!(%Keila.Tracking.Click{link_id: link.id, message_id: first.id})
    end

    assert [%{url: "https://example.org/a", clicks: 3, emails: 1, rate: 50.0}] =
             [campaign] |> CampaignStats.rows() |> DossierStats.links()
  end

  test "rates of events and date polls", %{project: project, group: group} do
    {:ok, event} =
      Keila.Events.create_event(project.id, %{
        "title" => "General assembly",
        "starts_at" => ~U[2026-11-20 18:00:00Z],
        "time_zone" => "Etc/UTC"
      })

    contacts = for _ <- 1..4, do: insert!(:contact, project_id: project.id)
    {:ok, _} = Keila.Events.add_participants(event, Enum.map(contacts, & &1.id), :system)

    [a, b, c, _d] = Keila.Events.get_event_participants(event)
    set!(a, state: :accepted, attendance: :present)
    set!(b, state: :declined, attendance: :absent)
    set!(c, state: :pending)

    event = event |> Ecto.Changeset.change(invitations_sent_at: @sent_at) |> Repo.update!()

    assert [%{invited: invited, replied: 2, present: 1, recorded: 2, attendance_rate: 50.0}] =
             DossierStats.events([event])

    assert invited >= 3
    {:ok, 1} = CampaignGroups.set_events(group, [event.id])
    poll = Repo.insert!(%Keila.Polls.Poll{project_id: project.id, title: "Which evening"})
    assert DossierStats.polls([poll]) == []

    assert [%{sent: 0, opened: nil, attended: 50.0, answered: nil}] =
             DossierStats.comparison([group])
  end

  defp set!(participant, changes),
    do: participant |> Ecto.Changeset.change(changes) |> Repo.update!()
end
