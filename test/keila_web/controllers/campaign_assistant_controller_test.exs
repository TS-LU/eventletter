defmodule KeilaWeb.CampaignAssistantControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    %{conn: conn, project: project, sender: sender}
  end

  defp create(conn, project, params) do
    post(conn, Routes.campaign_assistant_path(conn, :create, project.id), %{"campaign" => params})
  end

  defp path(conn, project, campaign, step),
    do: Routes.campaign_assistant_path(conn, :show, project.id, campaign.id, step)

  defp latest(project), do: Keila.Mailings.get_latest_project_campaign(project.id)

  test "the first step creates a visual draft", %{conn: conn, project: project} do
    body = html_response(get(conn, Routes.campaign_assistant_path(conn, :new, project.id)), 200)
    assert body =~ "data-assistant-progress"

    conn1 = create(conn, project, %{"subject" => "Summer party", "kind" => "visual"})
    campaign = latest(project)

    assert redirected_to(conn1) == path(conn, project, campaign, "recipients")
    assert campaign.subject == "Summer party"
    assert campaign.settings.type == :mjml
    assert campaign.data["editor"] == "visual"
    assert campaign.mjml_body =~ "<mjml"
    refute campaign.sent_at
  end

  test "simple text starts with the default text", %{conn: conn, project: project} do
    create(conn, project, %{"subject" => "News", "kind" => "markdown"})
    campaign = latest(project)

    assert campaign.settings.type == :markdown
    assert campaign.text_body != ""
  end

  test "a missing subject is asked again", %{conn: conn, project: project} do
    conn1 = create(conn, project, %{"subject" => "", "kind" => "visual"})

    assert html_response(conn1, 400) =~ "data-assistant-progress"
    refute latest(project)
  end

  test "recipients and sender are saved and every step opens", %{
    conn: conn,
    project: project,
    sender: sender
  } do
    insert!(:contact, project_id: project.id)
    create(conn, project, %{"subject" => "News", "kind" => "visual"})
    campaign = latest(project)

    conn1 =
      put(
        conn,
        Routes.campaign_assistant_path(conn, :update, project.id, campaign.id, "recipients"),
        %{"campaign" => %{"segment_id" => "", "sender_id" => sender.id}}
      )

    assert redirected_to(conn1) == path(conn, project, campaign, "content")
    assert latest(project).sender_id == sender.id

    for step <- ~w(start recipients content review) do
      assert html_response(get(conn, path(conn, project, campaign, step)), 200)
    end

    review = html_response(get(conn, path(conn, project, campaign, "review")), 200)
    assert review =~ ~r/data-recipients>\s*[^<]*: 1\s*</
    assert review =~ "assistant=1"
  end

  test "a sender of another project is refused", %{conn: conn, project: project} do
    create(conn, project, %{"subject" => "News", "kind" => "visual"})
    campaign = latest(project)
    user = insert!(:activated_user)
    {:ok, foreign} = Keila.Projects.create_project(user.id, params(:project))
    other = insert!(:mailings_sender, project_id: foreign.id)

    conn1 =
      put(
        conn,
        Routes.campaign_assistant_path(conn, :update, project.id, campaign.id, "recipients"),
        %{"campaign" => %{"segment_id" => "", "sender_id" => other.id}}
      )

    assert html_response(conn1, 400)
    refute latest(project).sender_id == other.id
  end

  test "the editor links back only when opened from the assistant", %{
    conn: conn,
    project: project
  } do
    create(conn, project, %{"subject" => "News", "kind" => "markdown"})
    campaign = latest(project)
    editor = Routes.campaign_path(conn, :edit, project.id, campaign.id)
    back = path(conn, project, campaign, "review")

    assert html_response(get(conn, editor <> "?assistant=1"), 200) =~ back
    refute html_response(get(conn, editor), 200) =~ back
  end

  test "a sent email is not changed", %{conn: conn, project: project} do
    campaign =
      insert!(:mailings_campaign, project_id: project.id, sent_at: ~U[2026-01-01 10:00:00Z])

    conn1 =
      put(
        conn,
        Routes.campaign_assistant_path(conn, :update, project.id, campaign.id, "start"),
        %{"campaign" => %{"subject" => "Changed"}}
      )

    assert redirected_to(conn1) == Routes.campaign_path(conn, :edit, project.id, campaign.id)
    assert Keila.Mailings.get_campaign(campaign.id).subject == campaign.subject
  end

  test "an email of another project is not found", %{conn: conn, project: project} do
    user = insert!(:activated_user)
    {:ok, foreign} = Keila.Projects.create_project(user.id, params(:project))
    other = insert!(:mailings_campaign, project_id: foreign.id)

    assert_error_sent 404, fn -> get(conn, path(conn, project, other, "start")) end
  end
end
