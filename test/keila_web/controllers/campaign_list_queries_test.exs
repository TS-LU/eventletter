defmodule KeilaWeb.CampaignListQueriesTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    segment = insert!(:contacts_segment, project_id: project.id, filter: %{})
    %{conn: conn, project: project, segment: segment}
  end

  defp campaigns!(project, segment, n) do
    for i <- 1..n do
      insert!(:mailings_campaign,
        project_id: project.id,
        segment_id: segment.id,
        sent_at: if(rem(i, 2) == 0, do: ~U[2026-11-01 10:00:00Z])
      )
    end
  end

  defp queries(conn, project) do
    test = self()
    handler = "campaign-list-#{inspect(test)}"

    :telemetry.attach(
      handler,
      [:keila, :repo, :query],
      fn _, _, _, _ -> if self() == test, do: send(test, :query) end,
      nil
    )

    html = conn |> get(Routes.campaign_path(conn, :index, project.id)) |> html_response(200)
    :telemetry.detach(handler)
    {count_messages(0), html}
  end

  defp count_messages(n) do
    receive do
      :query -> count_messages(n + 1)
    after
      0 -> n
    end
  end

  test "the list needs the same number of queries for any number of campaigns",
       %{conn: conn, project: project, segment: segment} do
    campaigns!(project, segment, 2)
    {few, _} = queries(conn, project)

    campaigns!(project, segment, 6)
    {many, html} = queries(conn, project)

    assert few > 0
    assert many == few
    assert html =~ segment.name
  end
end
