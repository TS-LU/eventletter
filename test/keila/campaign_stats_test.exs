defmodule Keila.CampaignStatsTest do
  use Keila.DataCase, async: true

  alias Keila.CampaignStats

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  @now ~U[2026-11-15 10:00:00Z]

  defp campaign!(project, attrs \\ []) do
    insert!(:mailings_campaign, Keyword.merge([project_id: project.id, sent_at: @now], attrs))
  end

  defp messages!(campaign, specs) do
    for spec <- specs do
      insert!(
        :message,
        [campaign_id: campaign.id, project_id: campaign.project_id] ++
          Enum.map(spec, fn key -> {key, @now} end)
      )
    end
  end

  test "adds up sent campaigns and computes rates on the sent emails", %{project: project} do
    a = campaign!(project)
    b = campaign!(project, sent_at: ~U[2026-10-01 10:00:00Z])
    draft = campaign!(project, sent_at: nil)

    messages!(a, [
      [:sent_at, :opened_at, :clicked_at],
      [:sent_at, :opened_at],
      [:sent_at],
      [:failed_at]
    ])

    messages!(b, [[:sent_at, :unsubscribed_at], [:sent_at, :opened_at]])

    rows = CampaignStats.rows([a, b, draft])
    assert Enum.map(rows, & &1.campaign.id) == [a.id, b.id]
    assert [%{recipients: 4, sent: 3, failed: 1, opened: 2, clicked: 1}, %{sent: 2}] = rows

    summary = CampaignStats.summary(rows)
    assert summary.campaigns == 2
    assert summary.sums.sent == 5
    assert summary.rates.opened == 60.0
    assert summary.rates.clicked == 20.0
    assert summary.rates.unsubscribed == 20.0
    refute summary.bounces_recorded?

    assert [%{month: ~D[2026-10-01]}, %{month: ~D[2026-11-01], rates: %{opened: 66.7}}] =
             CampaignStats.by_month(rows)
  end

  test "campaigns without tracking are left out of open and click rates", %{project: project} do
    tracked = campaign!(project)
    untracked = campaign!(project, settings: %{type: :text, do_not_track: true})
    messages!(tracked, [[:sent_at, :opened_at], [:sent_at]])
    messages!(untracked, [[:sent_at], [:sent_at]])

    summary = [tracked, untracked] |> CampaignStats.rows() |> CampaignStats.summary()
    assert summary.untracked_campaigns == 1
    assert summary.rates.opened == 50.0
    assert summary.sums.sent == 4
  end

  test "bounces are recorded only for senders that report them", %{project: project} do
    ses =
      insert!(:mailings_sender,
        project_id: project.id,
        config: %{type: "ses", ses_region: "eu-west-1", ses_access_key: "a", ses_secret: "b"}
      )

    campaign = campaign!(project, sender_id: ses.id)
    messages!(campaign, [[:sent_at, :hard_bounce_received_at]])

    summary = [campaign] |> CampaignStats.rows() |> CampaignStats.summary()
    assert summary.bounces_recorded?
    assert summary.sums.hard_bounces == 1
  end

  test "monthly rates need no extra sender queries", %{project: project} do
    sender = insert!(:mailings_sender, project_id: project.id)

    rows =
      CampaignStats.rows([
        campaign!(project, sender_id: sender.id),
        campaign!(project, sender_id: sender.id, sent_at: ~U[2026-10-01 10:00:00Z])
      ])

    owner = self()
    id = make_ref()

    :ok =
      :telemetry.attach(
        id,
        [:keila, :repo, :query],
        fn _, _, _, _ ->
          if self() == owner, do: send(owner, :monthly_query)
        end,
        nil
      )

    try do
      assert length(CampaignStats.by_month(rows)) == 2
      refute_received :monthly_query
    after
      :telemetry.detach(id)
    end
  end

  test "no rates without sent emails" do
    summary = CampaignStats.summary([])
    assert summary.rates.opened == nil
    refute summary.bounces_recorded?
  end
end
