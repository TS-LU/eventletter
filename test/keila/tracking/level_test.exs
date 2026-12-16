defmodule Keila.Tracking.LevelTest do
  use Keila.DataCase, async: true

  alias Keila.ProjectSettings
  alias Keila.Tracking.Level

  setup do
    project = insert!(:project, group: insert!(:group))
    campaign = insert!(:mailings_campaign, project: project)
    %{project: project, campaign: %{campaign | settings: %{tracking: nil}}}
  end

  defp recipients!(campaign, n),
    do: insert_n!(:message, n, fn _ -> [campaign: campaign, project_id: campaign.project_id] end)

  test "nothing is measured unless the project says so", %{campaign: campaign} do
    recipients!(campaign, 5)
    assert Level.for_message(campaign, %Keila.Mailings.Message{}) == :off
  end

  test "counts from five recipients on", %{project: project, campaign: campaign} do
    {:ok, _} = ProjectSettings.update(project.id, %{"tracking_level" => "counted"})
    recipients!(campaign, 4)
    assert Level.for_message(campaign, %Keila.Mailings.Message{}) == :off
    recipients!(campaign, 1)
    assert Level.for_message(campaign, %Keila.Mailings.Message{}) == :counted
  end

  test "a campaign can only be stricter", %{project: project, campaign: campaign} do
    {:ok, _} = ProjectSettings.update(project.id, %{"tracking_level" => "counted"})
    recipients!(campaign, 5)

    assert Level.for_message(%{campaign | settings: %{tracking: :off}}, nil) == :off
    assert Level.for_message(%{campaign | settings: %{do_not_track: true}}, nil) == :off
    assert Level.for_message(%{campaign | settings: %{tracking: :personal}}, nil) == :counted
  end
end
