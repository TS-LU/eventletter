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

  describe "a poll with answers" do
    defp answered_poll!(project, attrs) do
      {:ok, poll} =
        Polls.create_poll(
          project.id,
          Map.merge(
            %{
              "title" => "Meeting",
              "time_zone" => "Etc/UTC",
              "options" => [
                %{"starts_at" => ~U[2099-03-02 18:00:00Z]},
                %{"starts_at" => ~U[2099-03-03 18:00:00Z]}
              ]
            },
            attrs
          )
        )

      contacts = insert_n!(:contact, 4, fn _ -> [project_id: project.id] end)
      {:ok, 4} = Polls.add_participants(poll, Enum.map(contacts, & &1.id))
      {:ok, _} = Polls.open_poll(poll)
      poll = Polls.get_poll(poll.id)
      [a, b] = Enum.map(poll.options, &to_string(&1.id))

      # Not in the order of the list
      for participant <- poll |> Polls.get_poll_participants() |> Enum.reverse() do
        remark = if Polls.remarks?(poll), do: [remark: "I bring cake"], else: []
        {:ok, _} = Polls.answer_all(participant, %{a => "yes", b => "no"}, remark)
      end

      {:ok, _} = Polls.close_poll(poll, a)
      Polls.get_poll(poll.id)
    end

    defp snapshot_rows(entry, table) do
      Enum.find_value(entry.snapshot["tables"], &if(&1["table"] == table, do: &1["rows"]))
    end

    test "comes back with the answers and the chosen date, without remarks", %{project: project} do
      poll = answered_poll!(project, %{"allow_remarks" => true})
      totals = Polls.totals(poll)
      people = Polls.answers_by_person(poll) |> Map.new(fn {p, answers} -> {p.id, answers} end)
      [participant | _] = Polls.get_poll_participants(poll)

      for {kind, state} <- [invitation: :sent, date_fixed: :pending] do
        Repo.insert!(%Polls.Notification{
          project_id: project.id,
          poll_id: poll.id,
          participant_id: participant.id,
          kind: kind,
          state: state,
          dedupe_key: "#{kind}:#{participant.id}"
        })
      end

      assert :ok = Polls.delete_poll(poll)
      refute Polls.get_poll(poll.id)
      assert Repo.aggregate(Polls.Vote, :count) == 0

      entry = only_entry(project)
      refute inspect(Repo.get!(Entry, entry.id).snapshot) =~ "cake"
      assert {:ok, _} = Trash.restore(project.id, entry.id)

      restored = Polls.get_poll(poll.id)
      assert restored.state == :closed
      assert restored.chosen_option_id == poll.chosen_option_id
      assert Polls.totals(restored) == totals

      assert Map.new(Polls.answers_by_person(restored), fn {p, answers} -> {p.id, answers} end) ==
               people

      assert Enum.all?(Polls.get_poll_participants(restored), &is_nil(&1.remark))
      # An email whose job is gone can be sent again
      assert [%{kind: :invitation}] = Repo.all(Polls.Notification)
    end

    test "without names is copied without time and order", %{project: project} do
      poll = answered_poll!(project, %{"anonymous" => true})
      totals = Polls.totals(poll)
      assert map_size(totals) == 2
      {:ok, _} = Polls.archive_poll(poll)
      assert :ok = Polls.delete_poll(poll)

      entry = Repo.get!(Entry, only_entry(project).id)
      votes = snapshot_rows(entry, "poll_votes")
      assert length(votes) == 8
      assert Enum.all?(votes, &is_nil(&1["participant_id"]))

      created = DateTime.to_naive(poll.inserted_at)

      for vote <- votes,
          time <- [vote["inserted_at"], vote["updated_at"]],
          do: assert(NaiveDateTime.from_iso8601!(time) == created)

      for table <- ["poll_votes", "poll_participants"] do
        ids = entry |> snapshot_rows(table) |> Enum.map(& &1["id"])
        assert ids == Enum.sort(ids)
      end

      assert {:ok, _} = Trash.restore(project.id, entry.id)
      restored = Polls.get_poll(poll.id)
      assert restored.state == :archived
      assert Polls.totals(restored) == totals
    end

    test "comes back without a contact that was deleted meanwhile", %{project: project} do
      poll = answered_poll!(project, %{})
      [participant | _] = Polls.get_poll_participants(poll)
      :ok = Polls.delete_poll(poll)
      [entry] = Trash.list(project.id).data
      Keila.Contacts.delete_contact(participant.contact_id)

      assert {:ok, _} = Trash.restore(project.id, entry.id)
      restored = Repo.get!(Polls.Participant, participant.id)
      assert is_nil(restored.contact_id)
      assert restored.link_version == participant.link_version + 1
    end

    test "leaves its event and its dossier", %{project: project} do
      poll = answered_poll!(project, %{})
      {:ok, event} = Polls.create_event(poll, :system)
      {:ok, group} = Keila.CampaignGroups.create_group(project.id, %{"name" => "Spring"})
      {:ok, 1} = Keila.CampaignGroups.set_polls(group, [poll.id])

      assert :ok = Polls.delete_poll(Polls.get_poll(poll.id))
      assert Keila.Events.get_event(event.id)
      assert Repo.get(Keila.CampaignGroups.Group, group.id)

      assert {:ok, _} = Trash.restore(project.id, only_entry(project).id)
      assert Polls.get_poll(poll.id).event_id == event.id
      assert [%{id: id}] = Keila.CampaignGroups.list_polls(group)
      assert id == poll.id
    end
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
