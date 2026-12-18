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

  test "summarized opens no longer imply a zero weekly rate", %{project: project} do
    campaign = insert!(:mailings_campaign, project_id: project.id, sent_at: @sent_at)
    message(campaign, project, [])
    Repo.insert!(%Keila.Tracking.CampaignTotal{campaign_id: campaign.id, opened: 1})
    rows = CampaignStats.rows([campaign])
    assert CampaignStats.summary(rows).rates.opened == 100.0
    assert DossierStats.first_week(rows) == []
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

  test "anonymous clicks have a total but no recipient rate", %{project: project} do
    url = "https://example.org/program"

    campaign =
      insert!(:mailings_campaign, project_id: project.id, sent_at: @sent_at, text_body: url)

    for _ <- 1..5, do: message(campaign, project, [])
    link = Repo.insert!(%Keila.Tracking.Link{campaign_id: campaign.id, url: url})

    Repo.insert!(%Keila.Tracking.LinkCount{
      campaign_id: campaign.id,
      link_id: link.id,
      day: DateTime.to_date(@sent_at),
      count: 3
    })

    assert [%{url: ^url, clicks: 3, emails: nil, rate: nil}] =
             [campaign] |> CampaignStats.rows() |> DossierStats.links()

    assert [_, {_, [_, [^url, 3, nil, nil]]}] = Keila.Exports.Reports.campaign(campaign)
  end

  test "clicks per link count the emails once", %{project: project} do
    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sent_at: @sent_at,
        text_body: "See https://example.org/a"
      )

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

  test "targets filled in per recipient are counted without their address",
       %{project: project} do
    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sent_at: @sent_at,
        text_body:
          "https://example.org/page?a=1&b=2 and https://example.org/?who={{ contact.email }}"
      )

    for url <- [
          "https://example.org/page?a=1&b=2",
          "https://example.org/?who=ada@example.org",
          "https://example.org/?who=bob@example.org"
        ] do
      link = Repo.insert!(%Keila.Tracking.Link{url: url, campaign_id: campaign.id})
      recipient = message(campaign, project, clicked_at: @sent_at)
      Repo.insert!(%Keila.Tracking.Click{link_id: link.id, message_id: recipient.id})
    end

    links = [campaign] |> CampaignStats.rows() |> DossierStats.links()

    assert [
             %{url: nil, clicks: 2, emails: 2},
             %{url: "https://example.org/page?a=1&b=2", clicks: 1, emails: 1}
           ] = links

    refute inspect(links) =~ "ada@"

    # The sum is built before the statistics of the campaign are cut off
    for i <- 1..25 do
      url = "https://example.org/?who=#{i}@example.org"
      link = Repo.insert!(%Keila.Tracking.Link{url: url, campaign_id: campaign.id})
      recipient = message(campaign, project, clicked_at: @sent_at)
      Repo.insert!(%Keila.Tracking.Click{link_id: link.id, message_id: recipient.id})
    end

    static = Keila.Tracking.PublicLinks.static([campaign.id])

    assert [{nil, 27}, {"https://example.org/page?a=1&b=2", 1}] =
             Keila.Tracking.get_link_stats(campaign.id, static)
  end

  test "opt-out invitations count planned people as invited", %{project: project} do
    {:ok, event} =
      Keila.Events.create_event(project.id, %{
        "title" => "Barbecue",
        "starts_at" => ~U[2026-11-20 18:00:00Z],
        "time_zone" => "Etc/UTC",
        "reply_mode" => "opt_out"
      })

    contacts = for _ <- 1..2, do: insert!(:contact, project_id: project.id)
    {:ok, _} = Keila.Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    [a, b] = Keila.Events.get_event_participants(event)
    set!(a, state: :planned)
    set!(b, state: :declined)

    event =
      event |> Ecto.Changeset.change(invitations_sent_at: @sent_at) |> Repo.update!()

    assert [%{invited: 2, reply_rate: 50.0}] = DossierStats.events([event])

    Repo.delete!(Repo.get!(Keila.Contacts.Contact, a.contact_id))
    [{_, rows}, _] = Keila.Exports.Reports.event(event)
    assert ["Removed", 1] in rows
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
