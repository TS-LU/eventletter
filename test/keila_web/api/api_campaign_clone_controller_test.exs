defmodule KeilaWeb.ApiCampaignCloneControllerTest do
  use KeilaWeb.ApiCase

  alias Keila.Mailings.CampaignAttachments

  defp pdf_upload(name) do
    path = Path.join(System.tmp_dir!(), "clone-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "%PDF-1.4 agenda")
    on_exit(fn -> File.rm(path) end)
    %{path: path, filename: name}
  end

  describe "POST /api/v1/campaigns/:id/actions/clone" do
    test "copies the campaign with its files", %{authorized_conn: conn, project: project} do
      campaign =
        insert!(:mailings_campaign, project_id: project.id, subject: "Agenda", text_body: "Hi")

      {:ok, _} = CampaignAttachments.add(campaign, pdf_upload("agenda.pdf"))

      conn = post_json(conn, "/api/v1/campaigns/#{campaign.id}/actions/clone", %{})

      assert %{"data" => %{"id" => id, "subject" => "Agenda", "text_body" => "Hi"}} =
               json_response(conn, 200)

      assert id != campaign.id
      assert [%{filename: "agenda.pdf"}] = CampaignAttachments.list(id)
      assert [%{filename: "agenda.pdf"}] = CampaignAttachments.list(campaign.id)
    end

    test "sets subject, segment and sender of the copy", %{
      authorized_conn: conn,
      project: project
    } do
      campaign = insert!(:mailings_campaign, project_id: project.id, subject: "Agenda")
      %{id: sender_id} = insert!(:mailings_sender, project_id: project.id)
      %{id: segment_id} = insert!(:contacts_segment, project_id: project.id)

      body = %{
        "data" => %{
          "subject" => "Agenda (again)",
          "sender_id" => sender_id,
          "segment_id" => segment_id
        }
      }

      conn = post_json(conn, "/api/v1/campaigns/#{campaign.id}/actions/clone", body)

      assert %{
               "data" => %{
                 "subject" => "Agenda (again)",
                 "sender_id" => ^sender_id,
                 "segment_id" => ^segment_id,
                 "sent_at" => nil
               }
             } = json_response(conn, 200)
    end

    test "the copy of a sent campaign is a draft", %{authorized_conn: conn, project: project} do
      sent_at = DateTime.utc_now() |> DateTime.truncate(:second)
      campaign = insert!(:mailings_campaign, project_id: project.id, sent_at: sent_at)

      conn = post_json(conn, "/api/v1/campaigns/#{campaign.id}/actions/clone", %{})
      assert %{"data" => %{"sent_at" => nil, "scheduled_for" => nil}} = json_response(conn, 200)
    end

    test "rejects a segment of another project", %{
      authorized_conn: conn,
      project: project,
      user: user
    } do
      campaign = insert!(:mailings_campaign, project_id: project.id)
      {:ok, other_project} = Keila.Projects.create_project(user.id, params(:project))
      %{id: segment_id} = insert!(:contacts_segment, project_id: other_project.id)

      conn =
        post_json(conn, "/api/v1/campaigns/#{campaign.id}/actions/clone", %{
          "data" => %{"segment_id" => segment_id}
        })

      assert json_response(conn, 400)
    end

    test "returns 404 for a campaign of another project", %{authorized_conn: conn, user: user} do
      {:ok, other_project} = Keila.Projects.create_project(user.id, params(:project))
      other = insert!(:mailings_campaign, project_id: other_project.id)
      conn = post_json(conn, "/api/v1/campaigns/#{other.id}/actions/clone", %{})
      assert json_response(conn, 404)
    end
  end
end
