defmodule Keila.TrashTest do
  use Keila.DataCase, async: true

  alias Keila.{Contacts, Events, Mailings, Polls, Trash}
  alias Keila.Events.Reminders
  alias Keila.Trash.Entry

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    {:ok, other} = Keila.Projects.create_project(user.id, params(:project))
    sender = insert!(:mailings_sender, project_id: project.id)
    %{project: project, other: other, sender: sender}
  end

  defp only_entry(project) do
    assert %{data: [entry]} = Trash.list(project.id)
    entry
  end

  test "a deleted contact can be restored under its old id", %{project: project} do
    contact = insert!(:contact, project_id: project.id, data: %{"club" => "A"})
    :ok = Contacts.delete_contact(contact.id)
    refute Contacts.get_contact(contact.id)

    entry = only_entry(project)
    assert entry.kind == :contact
    assert entry.label == contact.email
    assert Trash.counts(project.id) == %{contact: 1}

    assert {:ok, _} = Trash.restore(project.id, entry.id)
    restored = Contacts.get_contact(contact.id)
    assert restored.email == contact.email
    assert restored.data == %{"club" => "A"}
    assert %{data: []} = Trash.list(project.id)
  end

  test "contact deletion clears the copies in the send log", %{project: project} do
    contact = insert!(:contact, project_id: project.id)
    other = insert!(:contact, project_id: project.id)

    message =
      insert!(:message,
        project_id: project.id,
        contact_id: contact.id,
        recipient_email: contact.email,
        recipient_name: contact.first_name,
        status: :sent
      )

    attachment =
      Keila.Mailings.MessageAttachment.data_changeset(%{
        message_id: message.id,
        data: "data",
        filename: "file.txt",
        content_type: "text/plain"
      })
      |> Repo.insert!()

    control = insert!(:message, project_id: project.id, contact_id: other.id)
    :ok = Contacts.delete_project_contacts(project.id, filter: %{"id" => contact.id})
    assert [:contact] = Trash.delete(project.id, [only_entry(project).id])

    assert %{status: :sent, recipient_email: nil, recipient_name: nil, text_body: nil} =
             Repo.reload!(message)

    refute Repo.reload(attachment)
    assert Repo.reload!(control).recipient_email == control.recipient_email
  end

  test "bulk deletes put every contact into the trash", %{project: project} do
    insert_n!(:contact, 3, fn _ -> [project_id: project.id] end)
    :ok = Contacts.delete_project_contacts(project.id)
    assert Trash.counts(project.id) == %{contact: 3}
  end

  test "a contact is not restored when its email address is taken", %{project: project} do
    contact = insert!(:contact, project_id: project.id)
    :ok = Contacts.delete_contact(contact.id)
    entry = only_entry(project)
    insert!(:contact, project_id: project.id, email: contact.email)

    assert {:error, :email_taken} = Trash.restore(project.id, entry.id)
    assert only_entry(project).id == entry.id
  end

  test "an entry of another project is not found", %{project: project, other: other} do
    contact = insert!(:contact, project_id: project.id)
    :ok = Contacts.delete_contact(contact.id)
    entry = only_entry(project)

    assert {:error, :not_found} = Trash.restore(other.id, entry.id)
    assert {:error, :not_found} = Trash.restore(project.id, "tr_invalid")
    assert [] = Trash.delete(other.id, [entry.id])
    assert [:contact] = Trash.delete(project.id, [entry.id])
    refute Contacts.get_contact(contact.id)
  end

  test "a campaign comes back as a draft without a deleted sender", %{
    project: project,
    other: other
  } do
    sender = insert!(:mailings_sender, project_id: project.id)

    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        sender_id: sender.id,
        sent_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )

    # Another project cannot put this campaign into its trash.
    :ok = Mailings.delete_project_campaigns(other.id, [campaign.id])
    assert %{data: []} = Trash.list(other.id)
    assert Mailings.get_campaign(campaign.id)

    :ok = Mailings.delete_project_campaigns(project.id, [campaign.id])
    :ok = Mailings.delete_sender(sender.id)
    entry = only_entry(project)
    assert entry.label == campaign.subject

    assert {:ok, _} = Trash.restore(project.id, entry.id)
    restored = Mailings.get_campaign(campaign.id)
    assert restored.subject == campaign.subject
    assert is_nil(restored.sent_at)
    assert is_nil(restored.sender_id)
  end

  test "campaign deletion locks the campaign before taking its snapshot", %{project: project} do
    campaign = insert!(:mailings_campaign, project_id: project.id)
    handler = make_ref()

    :ok =
      :telemetry.attach(
        handler,
        [:keila, :repo, :query],
        fn _, _, meta, owner ->
          if self() == owner do
            cond do
              meta.query =~ "FOR UPDATE" -> send(owner, {:step, :lock})
              meta.query =~ "INSERT INTO trash_entries" -> send(owner, {:step, :copy})
              true -> :ok
            end
          end
        end,
        self()
      )

    try do
      :ok = Mailings.delete_project_campaigns(project.id, [campaign.id])
      assert_received {:step, first}
      assert first == :lock
      assert_received {:step, :copy}
    after
      :telemetry.detach(handler)
    end
  end

  test "an event draft comes back with participants and reminder rules", %{
    project: project,
    sender: sender
  } do
    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "Spring meeting",
        "starts_at" => ~U[2099-03-02 18:00:00Z],
        "time_zone" => "Europe/Luxembourg",
        "sender_id" => sender.id
      })

    contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
    {:ok, _} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    {:ok, _} = Reminders.add_rule(event, %{kind: "before_event", offset_hours: 24})
    # One invitee is deleted while the event is in the trash.
    {:ok, _} = Events.delete_event(event)
    :ok = Contacts.delete_contact(hd(contacts).id)

    entry = Enum.find(Trash.list(project.id).data, &(&1.kind == :event))
    assert {:ok, _} = Trash.restore(project.id, entry.id)

    restored = Events.get_event(event.id)
    assert restored.title == "Spring meeting"
    participants = Events.get_event_participants(restored)
    assert length(participants) == 2
    assert Enum.count(participants, &is_nil(&1.contact_id)) == 1
    assert [_] = Reminders.list_rules(restored)
  end

  test "a poll draft comes back with options and participants", %{
    project: project,
    sender: sender
  } do
    {:ok, poll} =
      Polls.create_poll(project.id, %{
        "title" => "Next meeting",
        "time_zone" => "Europe/Luxembourg",
        "sender_id" => sender.id,
        "options" => [%{"starts_at" => ~U[2099-03-02 18:00:00Z]}]
      })

    contact = insert!(:contact, project_id: project.id)
    {:ok, 1} = Polls.add_participants(poll, [contact.id])
    :ok = Polls.delete_poll(poll)
    refute Polls.get_poll(poll.id)

    entry = only_entry(project)
    assert {:ok, _} = Trash.restore(project.id, entry.id)
    restored = Polls.get_poll(poll.id)
    assert [_] = restored.options
    assert [_] = Polls.get_poll_participants(restored)
  end

  test "a restore runs only once", %{project: project} do
    contact = insert!(:contact, project_id: project.id)
    :ok = Contacts.delete_contact(contact.id)
    entry = only_entry(project)
    assert {:ok, _} = Trash.restore(project.id, entry.id)
    assert {:error, :not_found} = Trash.restore(project.id, entry.id)
  end

  test "an item that exists again is not restored twice", %{project: project} do
    contact = insert!(:contact, project_id: project.id)
    :ok = Trash.put_contacts([contact.id])
    entry = only_entry(project)
    assert {:error, :id_taken} = Trash.restore(project.id, entry.id)
  end

  test "expired entries are inaccessible before the daily cleanup", %{project: project} do
    contact = insert!(:contact, project_id: project.id)
    :ok = Contacts.delete_contact(contact.id)
    entry = only_entry(project)

    entry
    |> Ecto.Changeset.change(expires_at: DateTime.add(DateTime.utc_now(:second), -1, :second))
    |> Repo.update!()

    assert %{data: []} = Trash.list(project.id)
    assert Trash.counts(project.id) == %{}
    assert {:error, :not_found} = Trash.restore(project.id, entry.id)
    assert 1 == Trash.purge_expired()
  end

  test "expired entries are purged", %{project: project} do
    contact = insert!(:contact, project_id: project.id)
    :ok = Contacts.delete_contact(contact.id)
    entry = only_entry(project)
    assert KeilaWeb.TrashView.days_left(entry) == 30

    assert 0 == Trash.purge_expired()
    assert 1 == Trash.purge_expired(DateTime.add(DateTime.utc_now(), 31 * 86_400, :second))
    refute Repo.get(Entry, entry.id)
  end
end
