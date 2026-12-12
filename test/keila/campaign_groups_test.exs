defmodule Keila.CampaignGroupsTest do
  use Keila.DataCase, async: true

  alias Keila.{CampaignGroups, Mailings, Trash}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    {:ok, other} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project, other: other}
  end

  test "names are unique per project, case does not matter", %{project: project, other: other} do
    assert {:ok, _} = CampaignGroups.create_group(project.id, %{"name" => "Newsletter"})

    assert {:error, changeset} =
             CampaignGroups.create_group(project.id, %{"name" => " newsletter "})

    assert changeset.errors[:name]
    assert {:ok, _} = CampaignGroups.create_group(other.id, %{"name" => "Newsletter"})
    assert {:error, _} = CampaignGroups.create_group(project.id, %{"name" => ""})
  end

  test "a campaign can be in several groups; campaigns of other projects are ignored", %{
    project: project,
    other: other
  } do
    {:ok, a} = CampaignGroups.create_group(project.id, %{"name" => "A"})
    {:ok, b} = CampaignGroups.create_group(project.id, %{"name" => "B"})
    campaign = insert!(:mailings_campaign, project_id: project.id)
    foreign = insert!(:mailings_campaign, project_id: other.id)

    assert {:ok, 1} = CampaignGroups.set_campaigns(a, [campaign.id, foreign.id, "nmc_invalid"])
    assert :ok = CampaignGroups.put_campaign(b, campaign.id, true)
    assert {:error, :not_found} = CampaignGroups.put_campaign(b, foreign.id, true)

    assert CampaignGroups.campaign_ids(a) == [campaign.id]
    assert %{} = map = CampaignGroups.groups_by_campaign([campaign])
    assert map[campaign.id] |> Enum.map(& &1.name) == ["A", "B"]

    assert [{_, %{campaigns: 1}}, {_, %{campaigns: 1}}] =
             CampaignGroups.list_groups_with_counts(project.id)

    assert :ok = CampaignGroups.put_campaign(b, campaign.id, false)
    assert CampaignGroups.campaign_ids(b) == []
  end

  test "a group of another project is not found", %{project: project, other: other} do
    {:ok, group} = CampaignGroups.create_group(other.id, %{"name" => "Theirs"})
    refute CampaignGroups.get_project_group(project.id, group.id)
    refute CampaignGroups.get_project_group(project.id, "mcg_invalid")
    assert CampaignGroups.get_project_group(other.id, group.id)
  end

  test "deleting a group keeps its campaigns", %{project: project} do
    {:ok, group} = CampaignGroups.create_group(project.id, %{"name" => "A"})
    campaign = insert!(:mailings_campaign, project_id: project.id)
    {:ok, 1} = CampaignGroups.set_campaigns(group, [campaign.id])
    :ok = CampaignGroups.delete_group(group)
    assert Mailings.get_campaign(campaign.id)
    assert CampaignGroups.groups_by_campaign([campaign]) == %{}
  end

  test "a restored campaign is in its groups again, except deleted ones", %{project: project} do
    {:ok, kept} = CampaignGroups.create_group(project.id, %{"name" => "Kept"})
    {:ok, gone} = CampaignGroups.create_group(project.id, %{"name" => "Gone"})
    campaign = insert!(:mailings_campaign, project_id: project.id)
    :ok = CampaignGroups.put_campaign(kept, campaign.id, true)
    :ok = CampaignGroups.put_campaign(gone, campaign.id, true)

    :ok = Mailings.delete_project_campaigns(project.id, [campaign.id])
    assert CampaignGroups.campaign_ids(kept) == []
    :ok = CampaignGroups.delete_group(gone)

    [entry] = Trash.list(project.id).data
    assert {:ok, _} = Trash.restore(project.id, entry.id)
    assert CampaignGroups.campaign_ids(kept) == [campaign.id]
  end
end
