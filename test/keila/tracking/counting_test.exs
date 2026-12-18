defmodule Keila.Tracking.CountingTest do
  use KeilaWeb.ConnCase, async: false

  alias Keila.Mailings.CampaignRenderer
  alias Keila.ProjectSettings
  alias Keila.Tracking
  alias Keila.Tracking.LinkCount

  @body """
  <html><body>
  <a href="https://example.org/program">Program</a>
  <a href="https://example.org/me?email={{ contact.email }}">Mine</a>
  <a href="{{ unsubscribe_link }}">Unsubscribe</a>
  </body></html>
  """

  setup do
    project = insert!(:project, group: insert!(:group))
    {:ok, _} = ProjectSettings.update(project.id, %{"tracking_level" => "counted"})
    %{project: project}
  end

  defp render(project, recipients) do
    campaign =
      insert!(:mailings_campaign,
        project: project,
        html_body: @body,
        settings: %Keila.Mailings.Campaign.Settings{type: :html}
      )

    [message | _] =
      insert_n!(:message, recipients, fn _ ->
        [campaign: campaign, project_id: project.id]
      end)

    contact = insert!(:contact, project_id: project.id, email: "reader@example.org")

    output =
      CampaignRenderer.render(campaign, %{message | contact: contact, contact_id: contact.id})

    hrefs =
      output.html_body
      |> Floki.parse_document!()
      |> Floki.find("a")
      |> Enum.flat_map(&Floki.attribute(&1, "href"))

    {campaign, message, output.html_body, hrefs}
  end

  test "only links written for everyone become counting links, without a pixel", %{
    project: project
  } do
    {_campaign, message, html, [program, mine, unsubscribe]} = render(project, 5)

    assert program =~ "/t/c/"
    assert mine == "https://example.org/me?email=reader@example.org"
    assert unsubscribe =~ "/unsubscribe/"
    refute html =~ "<img"
    refute program =~ message.id
  end

  test "clicks are counted per link and day, not per reader", %{conn: conn, project: project} do
    {campaign, message, _html, [program | _]} = render(project, 5)
    path = URI.parse(program).path

    for _ <- 1..2 do
      assert conn |> get(path) |> redirected_to() == "https://example.org/program"
    end

    assert [%LinkCount{count: 2, day: day}] = Keila.Repo.all(LinkCount)
    assert day == Date.utc_today()
    assert [{"https://example.org/program", 2}] = Tracking.get_link_stats(campaign.id)
    assert Tracking.get_click_total(campaign.id) == 2
    assert Keila.Repo.aggregate(Keila.Tracking.Click, :count) == 0
    assert Keila.Repo.reload!(message).clicked_at == nil

    assert_error_sent 404, fn -> get(conn, path <> "x") end
  end

  test "turning off tracking preserves the redirect without counting", %{
    project: project,
    conn: conn
  } do
    {_campaign, _message, _html, [program | _]} = render(project, 5)
    {:ok, _} = ProjectSettings.update(project.id, %{"tracking_level" => "off"})

    assert conn |> get(URI.parse(program).path) |> redirected_to() ==
             "https://example.org/program"

    assert Keila.Repo.aggregate(LinkCount, :count) == 0
  end

  test "with fewer than five recipients nothing is counted", %{project: project} do
    {_campaign, _message, _html, [program | _]} = render(project, 4)
    assert program == "https://example.org/program"
  end
end
