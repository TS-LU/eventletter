defmodule Keila.Mailings.CampaignAttachmentsTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  alias Keila.{Contacts, Mailings, Projects}
  alias Keila.Events.Attachment
  alias Keila.Mailings.{CampaignAttachments, MessageAttachment}

  @pdf "%PDF-1.4\n1 0 obj << >> endobj\ntrailer << >>\n%%EOF\n"

  setup do
    _root = insert!(:group)
    user = insert!(:user)
    {:ok, project} = Projects.create_project(user.id, params(:project))

    sender =
      insert!(:mailings_sender,
        project_id: project.id,
        config: %Mailings.Sender.Config{type: "test"}
      )

    campaign = insert!(:mailings_campaign, project_id: project.id, sender_id: sender.id)
    %{project: project, campaign: campaign}
  end

  defp upload(content, filename \\ "invitation.pdf") do
    path =
      Path.join(System.tmp_dir!(), "campaign-attachment-#{System.unique_integer([:positive])}")

    File.write!(path, content)
    on_exit(fn -> File.rm(path) end)
    %{path: path, filename: filename}
  end

  defp insert_contacts(project, n) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    build_n(:contact, n, fn _ -> %{project_id: project.id} end)
    |> Enum.map(&Map.take(&1, [:project_id, :email, :first_name, :last_name, :status]))
    |> Enum.map(&Map.merge(&1, %{updated_at: now, inserted_at: now}))
    |> then(&Repo.insert_all(Contacts.Contact, &1))
  end

  test "adds, lists and removes PDF files", %{campaign: campaign} do
    assert {:ok, attachment} = CampaignAttachments.add(campaign, upload(@pdf, "../Card \"1\""))
    assert attachment.filename == "Card 1.pdf"
    assert attachment.data == nil

    assert [%Attachment{filename: "Card 1.pdf", byte_size: size}] =
             CampaignAttachments.list(campaign)

    assert size == byte_size(@pdf)
    assert CampaignAttachments.get(campaign, attachment.id).data == @pdf

    assert :ok = CampaignAttachments.delete(campaign, attachment.id)
    assert [] == CampaignAttachments.list(campaign)
    assert {:error, :not_found} = CampaignAttachments.delete(campaign, attachment.id)
  end

  test "only PDF files within the limits", %{campaign: campaign} do
    assert {:error, :not_a_pdf} = CampaignAttachments.add(campaign, upload("GIF89a"))

    big = @pdf <> :binary.copy("0", 6_000_000)
    assert {:ok, _} = CampaignAttachments.add(campaign, upload(big))
    assert {:error, :too_large} = CampaignAttachments.add(campaign, upload(big))

    for _ <- 1..4, do: assert({:ok, _} = CampaignAttachments.add(campaign, upload(@pdf)))
    assert {:error, :too_many_files} = CampaignAttachments.add(campaign, upload(@pdf))
  end

  test "files are fixed once sending has started", %{campaign: campaign} do
    {:ok, attachment} = CampaignAttachments.add(campaign, upload(@pdf))

    campaign =
      campaign
      |> Ecto.Changeset.change(sent_at: DateTime.utc_now() |> DateTime.truncate(:second))
      |> Repo.update!()

    assert {:error, :campaign_sent} = CampaignAttachments.add(campaign, upload(@pdf))
    assert {:error, :campaign_sent} = CampaignAttachments.delete(campaign, attachment.id)
  end

  test "a stale campaign cannot get files after sending started", %{campaign: campaign} do
    campaign
    |> Ecto.Changeset.change(sent_at: DateTime.utc_now() |> DateTime.truncate(:second))
    |> Repo.update!()

    # `campaign` still has `sent_at: nil`; the locked row is checked again
    assert {:error, :campaign_sent} = CampaignAttachments.add(campaign, upload(@pdf))
  end

  test "a stale campaign cannot lose files after sending started", %{
    campaign: campaign,
    project: project
  } do
    insert_contacts(project, 1)
    {:ok, file} = CampaignAttachments.add(campaign, upload(@pdf))
    assert :ok = Mailings.deliver_campaign(campaign.id)

    assert {:error, :campaign_sent} = CampaignAttachments.delete(campaign, file.id)
    assert CampaignAttachments.get(campaign, file.id).data == @pdf
  end

  test "every message carries the files as MIME attachments", %{
    project: project,
    campaign: campaign
  } do
    insert_contacts(project, 3)
    {:ok, _} = CampaignAttachments.add(campaign, upload(@pdf, "card.pdf"))
    {:ok, _} = CampaignAttachments.add(campaign, upload(@pdf, "map.pdf"))

    assert :ok = Mailings.deliver_campaign(campaign.id)
    assert 6 == Repo.aggregate(MessageAttachment, :count)

    assert %{success: 1} = Oban.drain_queue(queue: :campaign_renderer)
    :ok = schedule_messages()
    assert %{success: 3, failure: 0} = Oban.drain_queue(queue: :mailer)

    for _ <- 1..3 do
      assert_receive {:email, %Swoosh.Email{attachments: attachments}}
      assert ["card.pdf", "map.pdf"] == Enum.map(attachments, & &1.filename)
      assert Enum.all?(attachments, &(&1.data == @pdf and &1.content_type == "application/pdf"))
    end
  end

  test "the limits are checked again when sending starts", %{project: project, campaign: campaign} do
    insert_contacts(project, 1)

    for _ <- 1..6 do
      %{
        project_id: project.id,
        campaign_id: campaign.id,
        filename: "x.pdf",
        content_type: "application/pdf",
        byte_size: byte_size(@pdf),
        data: @pdf
      }
      |> Attachment.campaign_changeset()
      |> Repo.insert!()
    end

    assert {:error, :too_many_files} = Mailings.deliver_campaign(campaign.id)
    assert nil == Mailings.get_campaign(campaign.id).sent_at
  end

  test "copying a campaign copies its files, deleting removes them", %{campaign: campaign} do
    {:ok, _} = CampaignAttachments.add(campaign, upload(@pdf, "card.pdf"))

    assert {:ok, copy} = Mailings.clone_campaign(campaign.id)
    assert [%{filename: "card.pdf"}] = CampaignAttachments.list(copy)

    :ok = Mailings.delete_campaign(campaign.id)
    assert [] == CampaignAttachments.list(campaign.id)
    assert [_] = CampaignAttachments.list(copy)
  end

  test "test emails get the files", %{campaign: campaign} do
    {:ok, _} = CampaignAttachments.add(campaign, upload(@pdf, "card.pdf"))

    assert [%Swoosh.Attachment{filename: "card.pdf", data: @pdf}] =
             CampaignAttachments.swoosh_attachments(campaign)
  end

  test "a file belongs to exactly one event or campaign", %{project: project} do
    changeset =
      %Attachment{}
      |> Ecto.Changeset.change(%{
        project_id: project.id,
        filename: "x.pdf",
        content_type: "application/pdf",
        byte_size: 1,
        data: "x"
      })
      |> Ecto.Changeset.check_constraint(:campaign_id, name: :events_attachments_one_owner)

    assert {:error, %{errors: [campaign_id: _]}} = Repo.insert(changeset)
  end
end
