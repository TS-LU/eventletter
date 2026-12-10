defmodule Keila.ContentTemplatesTest do
  use Keila.DataCase, async: true

  alias Keila.ContentTemplates
  alias Keila.Mailings

  setup do
    group = insert!(:group)
    project = insert!(:project, group: group)
    %{project: project, group: group}
  end

  test "a campaign becomes a template and a template a new campaign", %{project: project} do
    sender = insert!(:mailings_sender, project_id: project.id)
    segment = insert!(:contacts_segment, project_id: project.id)

    {:ok, campaign} =
      Mailings.create_campaign(project.id, %{
        subject: "General meeting [DATE]",
        preview_text: "Agenda inside",
        text_body: "Dear members, ...",
        sender_id: sender.id,
        segment_id: segment.id,
        settings: %{type: :markdown, archive_attachments: true}
      })

    {:ok, template} = ContentTemplates.create_template_from_campaign(campaign, "General meeting")
    assert template.kind == :campaign
    assert template.payload["subject"] == "General meeting [DATE]"
    assert template.payload["settings"]["type"] == "markdown"
    refute Map.has_key?(template.payload, "sent_at")

    {:ok, copy} = ContentTemplates.create_campaign(template)
    assert copy.id != campaign.id
    assert copy.subject == "General meeting [DATE]"
    assert copy.preview_text == "Agenda inside"
    assert copy.text_body == "Dear members, ..."
    assert copy.sender_id == sender.id
    assert copy.segment_id == segment.id
    assert copy.settings.type == :markdown
    assert copy.settings.archive_attachments
    assert is_nil(copy.sent_at)
  end

  test "later changes to the template do not reach campaigns made from it", %{project: project} do
    {:ok, template} =
      ContentTemplates.create_campaign_template(project.id, %{
        "name" => "Committee",
        "subject" => "Committee meeting",
        "type" => "markdown"
      })

    {:ok, campaign} = ContentTemplates.create_campaign(template)

    edited = %{ContentTemplates.to_campaign(template) | subject: "Changed", text_body: "New"}
    {:ok, _template} = ContentTemplates.put_campaign(template, edited, %{"name" => "Board"})

    assert Mailings.get_campaign(campaign.id).subject == "Committee meeting"

    assert [%{name: "Board", payload: %{"subject" => "Changed"}}] =
             ContentTemplates.list_project_templates(project.id)
  end

  test "deleted sender, segment or layout are left out of the new campaign", %{project: project} do
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, template} =
      ContentTemplates.create_template(project.id, %{
        "name" => "Old",
        "payload" => %{
          "subject" => "Hello",
          "sender_id" => sender.id,
          "segment_id" => "nseg_doesnotexist",
          "settings" => %{"type" => "text"}
        }
      })

    Keila.Repo.delete!(sender)

    {:ok, campaign} = ContentTemplates.create_campaign(template)
    assert is_nil(campaign.sender_id)
    assert is_nil(campaign.segment_id)
    assert campaign.subject == "Hello"
  end

  test "duplicate, delete and access only within the project", %{project: project, group: group} do
    other = insert!(:project, group: group)
    {:ok, template} = ContentTemplates.create_template(project.id, %{"name" => "A"})

    {:ok, copy} = ContentTemplates.duplicate_template(template, "A (copy)")
    assert copy.id != template.id
    assert ContentTemplates.get_project_template(project.id, copy.id)
    refute ContentTemplates.get_project_template(other.id, copy.id)
    refute ContentTemplates.get_project_template(project.id, "not-an-id")

    :ok = ContentTemplates.delete_template(copy)
    assert [%{name: "A"}] = ContentTemplates.list_project_templates(project.id)
  end

  test "a name is required", %{project: project} do
    assert {:error, changeset} = ContentTemplates.create_template(project.id, %{"name" => " "})
    assert %{name: [_]} = errors_on(changeset)
  end

  test "a template without editor type opens with the Markdown editor", %{project: project} do
    {:ok, template} = ContentTemplates.create_template(project.id, %{"name" => "Bare"})
    assert ContentTemplates.to_campaign(template).settings.type == :markdown
  end

  describe "files" do
    alias Keila.ContentTemplates.Files
    alias Keila.Mailings.CampaignAttachments

    defp pdf_upload(name, content \\ "%PDF-1.4 test") do
      path = Path.join(System.tmp_dir!(), "ct-#{System.unique_integer([:positive])}.pdf")
      File.write!(path, content)
      on_exit(fn -> File.rm(path) end)
      %{path: path, filename: name}
    end

    test "files travel from campaign to template to new campaign as copies", %{
      project: project
    } do
      {:ok, campaign} =
        Mailings.create_campaign(project.id, %{subject: "Meeting", settings: %{type: :text}})

      {:ok, _} = CampaignAttachments.add(campaign, pdf_upload("agenda.pdf"))

      {:ok, template} = ContentTemplates.create_template_from_campaign(campaign, "Meeting")
      assert [%{filename: "agenda.pdf"}] = Files.list(template)

      {:ok, _} = Files.add(template, pdf_upload("map.pdf"))
      {:ok, new_campaign} = ContentTemplates.create_campaign(template)

      assert ["agenda.pdf", "map.pdf"] =
               new_campaign |> CampaignAttachments.list() |> Enum.map(& &1.filename)

      assert ["agenda.pdf"] = campaign |> CampaignAttachments.list() |> Enum.map(& &1.filename)

      {:ok, copy} = ContentTemplates.duplicate_template(template, "Meeting (copy)")
      assert length(Files.list(copy)) == 2

      [first | _] = Files.list(template)
      assert :ok = Files.delete(template, first.id)
      assert length(Files.list(template)) == 1
      assert length(Files.list(copy)) == 2
      assert length(CampaignAttachments.list(new_campaign)) == 2
    end

    test "only PDF files and the limits of campaign files", %{project: project} do
      {:ok, template} = ContentTemplates.create_template(project.id, %{"name" => "Files"})
      assert {:error, :not_a_pdf} = Files.add(template, pdf_upload("x.pdf", "not a pdf"))

      for i <- 1..Keila.Events.Attachment.max_files() do
        {:ok, _} = Files.add(template, pdf_upload("f#{i}.pdf"))
      end

      assert {:error, :too_many_files} = Files.add(template, pdf_upload("extra.pdf"))
    end
  end
end
