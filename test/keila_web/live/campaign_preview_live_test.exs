defmodule KeilaWeb.CampaignPreviewLiveTest do
  use KeilaWeb.ConnCase, async: true
  import Phoenix.LiveViewTest

  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    %{conn: conn, project: project}
  end

  defp open_editor(conn, project, test_string) do
    sender =
      insert!(:mailings_sender,
        project_id: project.id,
        config: %{type: "test", test_string: test_string}
      )

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        text_body: "Hello",
        settings: %{type: :markdown}
      )

    conn = get(conn, Routes.campaign_path(conn, :edit, project.id, campaign.id))
    {:ok, lv, _html} = live(conn)
    lv
  end

  test "a preview is sent and the dialog closes", %{conn: conn, project: project} do
    lv = open_editor(conn, project, nil)

    render_hook(lv, "send-preview", %{"emails" => "preview@example.org"})

    assert_push_event(lv, "preview-sent", %{})
    refute render(lv) =~ "There was an error sending the preview campaign."
  end

  test "a failed login at the mail server is shown instead of crashing", %{
    conn: conn,
    project: project
  } do
    lv = open_editor(conn, project, "deliver-auth-fail")

    html = render_hook(lv, "send-preview", %{"emails" => "preview@example.org"})

    assert html =~ "There was an error sending the preview campaign."
    assert html =~ "Login to the mail server failed."
    refute html =~ "192.0.2.1"
    assert Process.alive?(lv.pid)
  end

  test "render failures keep the preview dialog open", %{conn: conn, project: project} do
    lv = open_editor(conn, project, nil)
    contact = insert!(:contact, project_id: project.id)
    render_hook(lv, "update", %{"campaign" => %{"subject" => "Hello {{ world"}})

    html = render_hook(lv, "send-preview", %{"emails" => contact.email})
    assert html =~ "There was an error sending the preview campaign."
    assert html =~ "Invalid campaign settings."
    refute_received {:email, _}
  end

  test "readable messages for delivery errors" do
    assert KeilaWeb.CampaignView.preview_error(
             {:retries_exceeded, {:temporary_failure, ~c"192.0.2.1", :auth_failed}}
           ) =~ "Login to the mail server failed."

    assert KeilaWeb.CampaignView.preview_error(:timeout) =~ "did not answer in time"
    assert KeilaWeb.CampaignView.preview_error(:invalid_email) =~ "not valid"

    assert KeilaWeb.CampaignView.preview_error({:no_more_hosts, :econnrefused}) =~
             "did not accept the email"
  end
end
