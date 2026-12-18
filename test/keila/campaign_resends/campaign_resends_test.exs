defmodule Keila.CampaignResendsTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  import Ecto.Query

  alias Keila.CampaignResends
  alias Keila.Mailings
  alias Keila.Mailings.{CampaignAttachments, Message, MessageAttachment}

  setup do
    project = insert!(:project, group: insert!(:group))
    sender = insert!(:mailings_sender, project_id: project.id)
    segment = insert!(:contacts_segment, project_id: project.id, filter: %{"data.board" => "yes"})

    first =
      for i <- 1..2 do
        insert!(:contact, project_id: project.id, email: "member#{i}@example.org")
      end

    {:ok, campaign} =
      Mailings.create_campaign(project.id, %{
        subject: "General meeting",
        text_body: "Hello",
        sender_id: sender.id,
        settings: %{type: :text}
      })

    path = Path.join(System.tmp_dir!(), "resend-#{System.unique_integer([:positive])}.pdf")
    File.write!(path, "%PDF-1.4 agenda")
    on_exit(fn -> File.rm(path) end)
    {:ok, _} = CampaignAttachments.add(campaign, %{path: path, filename: "agenda.pdf"})

    :ok = Mailings.deliver_campaign(campaign.id)
    mark_sent(campaign)

    %{
      project: project,
      campaign: Mailings.get_campaign(campaign.id),
      first: first,
      segment: segment
    }
  end

  # What the render worker does in production: the address is recorded on
  # the message.
  defp mark_sent(campaign) do
    from(m in Message, where: m.campaign_id == ^campaign.id and m.status == :unrendered)
    |> Repo.all()
    |> Repo.preload(:contact)
    |> Enum.each(fn m ->
      m
      |> Ecto.Changeset.change(status: :sent, recipient_email: m.contact.email)
      |> Repo.update!()
    end)
  end

  test "new contacts of a segment get the campaign with its files, nobody twice", %{
    project: project,
    campaign: campaign,
    first: [member1, member2],
    segment: segment
  } do
    late =
      insert!(:contact,
        project_id: project.id,
        email: "late@example.org",
        data: %{"board" => "yes"}
      )

    _member_in_segment =
      member1 |> Ecto.Changeset.change(data: %{"board" => "yes"}) |> Repo.update!()

    # The contact was deleted and added again: same address, new contact.
    Repo.delete!(member2)

    _twin =
      insert!(:contact,
        project_id: project.id,
        email: "MEMBER2@example.org",
        data: %{"board" => "yes"}
      )

    preview = CampaignResends.preview(campaign, %{segment_id: segment.id})
    assert Enum.map(preview.recipients, & &1.email) == ["late@example.org"]

    assert preview.already |> Enum.map(& &1.email) |> Enum.sort() ==
             ["MEMBER2@example.org", "member1@example.org"]

    {:ok, resend} =
      CampaignResends.send(campaign, %{segment_id: segment.id}, [], {:user, nil})

    assert resend.recipients_count == 1
    assert resend.segment_name == segment.name

    [message] =
      Repo.all(
        from(m in Message, where: m.campaign_id == ^campaign.id and m.status == :unrendered)
      )

    assert message.contact_id == late.id

    assert [%{filename: "agenda.pdf"}] =
             Repo.all(from(a in MessageAttachment, where: a.message_id == ^message.id))

    assert_enqueued(
      worker: Keila.Mailings.CampaignRenderWorker,
      args: %{"campaign_id" => campaign.id}
    )

    # While those messages are being rendered, no further resend.
    assert {:error, :not_allowed} = CampaignResends.send(campaign, %{segment_id: segment.id})
  end

  test "addresses entered by hand; unknown and repeated ones are reported", %{
    project: project,
    campaign: campaign
  } do
    _new = insert!(:contact, project_id: project.id, email: "new@example.org")

    emails =
      CampaignResends.parse_emails("New@example.org, member1@example.org\nnobody@example.org")

    preview = CampaignResends.preview(campaign, %{emails: emails})

    assert Enum.map(preview.recipients, & &1.email) == ["new@example.org"]
    assert Enum.map(preview.already, & &1.email) == ["member1@example.org"]
    assert preview.unknown == ["nobody@example.org"]

    assert {:error, :no_recipients} =
             CampaignResends.send(campaign, %{emails: ["member1@example.org"]})
  end

  test "changed addresses are listed and can get the campaign at the new address", %{
    campaign: campaign,
    first: [member1, _]
  } do
    member1 |> Ecto.Changeset.change(email: "member1-new@example.org") |> Repo.update!()

    assert [%{old_email: "member1@example.org", new_email: "member1-new@example.org"}] =
             CampaignResends.changed_addresses(campaign)

    {:ok, resend} = CampaignResends.send(campaign, %{}, [member1.id])
    assert resend.recipients_count == 1
    assert resend.changed_addresses_count == 1
    assert [_] = CampaignResends.list(campaign)
  end

  test "resend respects registration-only contacts", %{
    project: project,
    campaign: campaign,
    segment: segment
  } do
    contact =
      insert!(:contact,
        project_id: project.id,
        data: %{"registration_only" => "yes", "board" => "yes"}
      )

    for selection <- [%{segment_id: segment.id}, %{emails: [String.downcase(contact.email)]}] do
      assert CampaignResends.preview(campaign, selection).recipients == []
      assert {:error, :no_recipients} = CampaignResends.send(campaign, selection)
    end
  end

  test "an unsent campaign cannot be resent", %{project: project} do
    {:ok, draft} =
      Mailings.create_campaign(project.id, %{subject: "Draft", settings: %{type: :text}})

    refute CampaignResends.allowed?(draft)
  end
end
