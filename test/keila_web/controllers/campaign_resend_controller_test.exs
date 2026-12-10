defmodule KeilaWeb.CampaignResendControllerTest do
  use KeilaWeb.ConnCase
  import Ecto.Query

  alias Keila.Mailings
  alias Keila.Mailings.Message
  alias Keila.Repo
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    sender = insert!(:mailings_sender, project_id: project.id)
    _first = insert!(:contact, project_id: project.id, email: "first@example.org")

    {:ok, campaign} =
      Mailings.create_campaign(project.id, %{
        subject: "Meeting",
        text_body: "Hi",
        sender_id: sender.id,
        settings: %{type: :text}
      })

    :ok = Mailings.deliver_campaign(campaign.id)

    from(m in Message, where: m.campaign_id == ^campaign.id)
    |> Repo.update_all(
      set: [
        status: :sent,
        recipient_email: "first@example.org",
        sent_at: DateTime.utc_now(:second)
      ]
    )

    %{conn: conn, project: project, campaign: campaign}
  end

  test "preview and send to an address entered by hand", %{
    conn: conn,
    project: project,
    campaign: campaign
  } do
    _late = insert!(:contact, project_id: project.id, email: "late@example.org")

    stats = get(conn, Routes.campaign_path(conn, :stats, project.id, campaign.id))
    assert html_response(stats, 200) =~ "Send to more recipients"

    html =
      conn
      |> recycle()
      |> get(
        Routes.campaign_resend_path(conn, :show, project.id, campaign.id,
          emails: "late@example.org, first@example.org",
          preview: "true"
        )
      )
      |> html_response(200)

    assert html =~ "1 new recipient"
    assert html =~ "late@example.org"
    assert html =~ "already got it: 1 contact"

    conn =
      post(recycle(conn), Routes.campaign_resend_path(conn, :create, project.id, campaign.id),
        emails: "late@example.org, first@example.org"
      )

    assert redirected_to(conn) == Routes.campaign_path(conn, :stats, project.id, campaign.id)
    assert Repo.aggregate(from(m in Message, where: m.campaign_id == ^campaign.id), :count) == 2
  end

  test "drafts have no resend page", %{conn: conn, project: project} do
    {:ok, draft} =
      Mailings.create_campaign(project.id, %{subject: "Draft", settings: %{type: :text}})

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.campaign_resend_path(conn, :show, project.id, draft.id))
    end
  end
end
