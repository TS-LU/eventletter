defmodule Keila.EventsTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  alias Keila.Events
  alias Keila.Events.{Event, Notification, Participant}

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    sender = insert!(:mailings_sender, project_id: project.id)
    %{project: project, sender: sender, user: user}
  end

  defp other_project(%{user: user}) do
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    project
  end

  defp future(hours \\ 48) do
    DateTime.utc_now() |> DateTime.add(hours * 3600, :second) |> DateTime.truncate(:second)
  end

  defp event!(project, attrs \\ %{}) do
    params =
      Map.merge(
        %{
          "title" => "Monthly meeting",
          "starts_at" => future(),
          "time_zone" => "Europe/Luxembourg",
          "reply_mode" => "opt_in"
        },
        attrs
      )

    {:ok, event} = Events.create_event(project.id, params)
    event
  end

  defp invite!(event, contacts, sender) do
    {:ok, event} = Events.update_event(event, %{"sender_id" => sender.id}, :system)
    {:ok, _} = Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    {:ok, _} = Events.send_invitations(event, :system)
    event = Repo.get!(Event, event.id)
    participants = Events.get_event_participants(event)
    {event, participants}
  end

  describe "event types" do
    test "defaults are copied into new events", %{project: project, sender: sender} do
      {:ok, type} =
        Events.create_type(project.id, %{
          "name" => "General assembly",
          "reply_mode" => "explicit",
          "allow_maybe" => true,
          "reply_deadline_hours" => 24,
          "language" => "de",
          "sender_id" => sender.id
        })

      starts_at = future(72)

      {:ok, event} =
        Events.create_event(project.id, %{
          "type_id" => type.id,
          "title" => "GA 2027",
          "starts_at" => DateTime.to_iso8601(starts_at),
          "time_zone" => "Europe/Luxembourg"
        })

      assert event.reply_mode == :explicit
      assert event.allow_maybe
      assert event.language == "de"
      assert event.sender_id == sender.id
      assert DateTime.diff(starts_at, event.reply_deadline) == 24 * 3600

      # Later changes to the type do not affect the event
      {:ok, _} = Events.update_type(type, %{"reply_mode" => "opt_out"})
      assert Repo.get!(Event, event.id).reply_mode == :explicit
    end

    test "type from another project is rejected", %{project: project} = ctx do
      other = other_project(ctx)
      {:ok, type} = Events.create_type(other.id, %{"name" => "Other", "reply_mode" => "opt_in"})

      assert {:error, changeset} =
               Events.create_event(project.id, %{
                 "type_id" => type.id,
                 "title" => "X",
                 "starts_at" => future(),
                 "time_zone" => "Europe/Luxembourg"
               })

      assert %{type_id: ["association not found"]} = errors_on(changeset)
    end
  end

  describe "event validation" do
    test "rejects unknown time zones, end before start and open mode", %{project: project} do
      assert {:error, cs} =
               Events.create_event(project.id, %{
                 "title" => "X",
                 "starts_at" => future(),
                 "ends_at" => future(1),
                 "time_zone" => "Mars/Olympus",
                 "reply_mode" => "open"
               })

      errors = errors_on(cs)
      assert errors[:time_zone]
      assert errors[:ends_at]
      assert errors[:reply_mode]
    end

    test "maybe is only allowed for explicit mode", %{project: project} do
      event = event!(project, %{"reply_mode" => "opt_in", "allow_maybe" => true})
      refute event.allow_maybe
    end
  end

  describe "invitations" do
    test "preview excludes unsubscribed contacts and existing participants", %{
      project: project
    } do
      active = insert!(:contact, project_id: project.id, data: %{"groupes" => ["membre"]})

      _unsub =
        insert!(:contact,
          project_id: project.id,
          status: :unsubscribed,
          data: %{"groupes" => ["membre"]}
        )

      _other = insert!(:contact, project_id: project.id)

      segment =
        insert!(:contacts_segment, project_id: project.id, filter: %{"data.groupes" => "membre"})

      event = event!(project)

      assert [%{id: id}] = Events.preview_invitees(event, [segment.id], [])
      assert id == active.id

      {:ok, 1} = Events.add_participants(event, [active.id], :system)
      assert [] == Events.preview_invitees(event, [segment.id], [])
    end

    test "initial state depends on the reply mode", %{project: project} do
      contact = insert!(:contact, project_id: project.id)

      for {mode, state} <- [
            opt_in: :pending,
            opt_out: :planned,
            explicit: :pending,
            info: :pending
          ] do
        event = event!(project, %{"reply_mode" => to_string(mode)})
        {:ok, 1} = Events.add_participants(event, [contact.id], :system)
        assert [%Participant{state: ^state}] = Events.get_event_participants(event)
      end
    end

    test "contacts of other projects cannot be added", %{project: project} = ctx do
      other = insert!(:contact, project_id: other_project(ctx).id)
      event = event!(project)
      assert {:ok, 0} = Events.add_participants(event, [other.id], :system)
    end

    test "opt-out with capacity rejects too many invitations", %{project: project} do
      contacts = insert_n!(:contact, 3, fn _ -> [project_id: project.id] end)
      event = event!(project, %{"reply_mode" => "opt_out", "capacity" => 2})

      assert {:error, :capacity_exceeded} =
               Events.add_participants(event, Enum.map(contacts, & &1.id), :system)
    end

    test "opt-out additions count guests and ignore declines", context do
      %{project: project, sender: sender} = context
      [a, b] = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
      draft = event!(project, %{"reply_mode" => "opt_out", "capacity" => 2, "max_guests" => 1})
      {event, [p]} = invite!(draft, [a], sender)
      assert {:ok, _} = Events.reply(p, :accept, guests: 1)
      assert {:error, :capacity_exceeded} = Events.add_participants(event, [b.id], :system)
      assert Events.places_taken(event) == 2
      assert {:ok, _} = Events.reply(p, :decline)
      assert {:ok, 1} = Events.add_participants(event, [b.id], :system)
    end

    test "sending creates one notification per participant and is idempotent", %{
      project: project,
      sender: sender
    } do
      contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
      {event, _participants} = invite!(event!(project), contacts, sender)

      assert event.state == :published
      assert event.invitations_sent_at
      assert 2 == Repo.aggregate(Notification, :count)
      assert_enqueued(worker: Keila.Events.NotificationWorker)

      assert {:ok, 0} = Events.send_invitations(event, :system)
      assert 2 == Repo.aggregate(Notification, :count)
    end

    test "sending requires a sender", %{project: project} do
      assert {:error, :no_sender} = Events.send_invitations(event!(project), :system)
    end

    test "reply mode cannot change after invitations were sent", %{
      project: project,
      sender: sender
    } do
      contact = insert!(:contact, project_id: project.id)
      {event, _} = invite!(event!(project), [contact], sender)

      assert {:error, changeset} =
               Events.update_event(event, %{"reply_mode" => "opt_out"}, :system)

      assert {"cannot be changed after invitations were sent", _} = changeset.errors[:reply_mode]
      assert Repo.get!(Event, event.id).reply_mode == :opt_in

      assert {:ok, %{reply_mode: :opt_in}} =
               Events.update_event(event, %{"reply_mode" => "opt_in"}, :system)
    end
  end

  describe "reply/3" do
    setup %{project: project} do
      contact = insert!(:contact, project_id: project.id)
      %{contact: contact}
    end

    test "opt-in: accept, decline and accept again", %{
      project: project,
      sender: sender,
      contact: contact
    } do
      {_event, [p]} = invite!(event!(project), [contact], sender)

      assert {:ok, %{state: :accepted, replied_by: :self}} = Events.reply(p, :accept)
      assert {:ok, %{state: :declined}} = Events.reply(p, :decline)
      assert {:ok, %{state: :accepted}} = Events.reply(p, :accept)
    end

    test "opt-out: planned is expected but not accepted", %{
      project: project,
      sender: sender,
      contact: contact
    } do
      {event, [p]} = invite!(event!(project, %{"reply_mode" => "opt_out"}), [contact], sender)

      assert p.state == :planned
      assert %{expected: 1, accepted: 0, planned: 1} = Events.counts(event)

      {:ok, _} = Events.reply(p, :decline)
      assert %{expected: 0, declined: 1} = Events.counts(event)

      {:ok, _} = Events.reply(p, :accept)
      assert %{expected: 1, accepted: 1} = Events.counts(event)
    end

    test "maybe only in explicit mode with allow_maybe", %{
      project: project,
      sender: sender,
      contact: contact
    } do
      {_e, [p]} = invite!(event!(project), [contact], sender)
      assert {:error, :invalid_action} = Events.reply(p, :maybe)

      contact2 = insert!(:contact, project_id: project.id)

      {_e, [p2]} =
        invite!(
          event!(project, %{"reply_mode" => "explicit", "allow_maybe" => true}),
          [contact2],
          sender
        )

      assert {:ok, %{state: :maybe}} = Events.reply(p2, :maybe)
    end

    test "info events take no replies", %{project: project, sender: sender, contact: contact} do
      {_e, [p]} = invite!(event!(project, %{"reply_mode" => "info"}), [contact], sender)
      assert {:error, :no_reply_possible} = Events.reply(p, :accept)
    end

    test "draft and cancelled events take no replies", %{
      project: project,
      sender: sender,
      contact: contact
    } do
      event = event!(project)
      {:ok, 1} = Events.add_participants(event, [contact.id], :system)
      [p] = Events.get_event_participants(event)
      assert {:error, :event_closed} = Events.reply(p, :accept)

      {event, [p]} = invite!(event, [], sender)
      {:ok, _} = Events.cancel_event(event, :system)
      assert {:error, :event_closed} = Events.reply(p, :accept)
    end

    test "deadline applies to participants but not to organisers", %{
      project: project,
      sender: sender,
      contact: contact
    } do
      {event, [p]} = invite!(event!(project), [contact], sender)

      past = DateTime.utc_now() |> DateTime.add(-60, :second) |> DateTime.truncate(:second)
      event |> Ecto.Changeset.change(reply_deadline: past) |> Repo.update!()

      assert {:error, :deadline_passed} = Events.reply(p, :accept)

      assert {:ok, %{state: :accepted, replied_by: :organiser}} =
               Events.reply(p, :accept, actor: {:user, 1})
    end

    test "change deadline blocks changes after the first reply", %{
      project: project,
      sender: sender,
      contact: contact
    } do
      {event, [p]} = invite!(event!(project), [contact], sender)
      {:ok, p} = Events.reply(p, :accept)

      past = DateTime.utc_now() |> DateTime.add(-60, :second) |> DateTime.truncate(:second)
      event |> Ecto.Changeset.change(change_deadline: past) |> Repo.update!()

      assert {:error, :change_deadline_passed} = Events.reply(p, :decline)
    end

    test "capacity is enforced", %{project: project, sender: sender} do
      contacts = insert_n!(:contact, 3, fn _ -> [project_id: project.id] end)
      {event, participants} = invite!(event!(project, %{"capacity" => 2}), contacts, sender)
      [p1, p2, p3] = participants

      assert {:ok, _} = Events.reply(p1, :accept)
      assert {:ok, _} = Events.reply(p2, :accept)
      assert {:error, :full} = Events.reply(p3, :accept)
      # Accepting again does not count twice
      assert {:ok, _} = Events.reply(p1, :accept)
      assert %{accepted: 2} = Events.counts(event)
    end

    test "changes are written to the audit log", %{
      project: project,
      sender: sender,
      contact: contact
    } do
      {event, [p]} = invite!(event!(project), [contact], sender)
      {:ok, _} = Events.reply(p, :accept)

      assert Enum.any?(Events.get_audit_entries(event), fn entry ->
               entry.action == "reply_changed" and entry.old_state == "pending" and
                 entry.new_state == "accepted" and entry.actor_type == :participant
             end)
    end

    test "deleted contacts can no longer reply and are counted as removed", %{
      project: project,
      sender: sender,
      contact: contact
    } do
      {event, [p]} = invite!(event!(project), [contact], sender)
      Repo.delete!(contact)

      assert {:error, :removed} = Events.reply(p.id, :accept)
      assert %{removed: 1, total: 0} = Events.counts(event)
    end
  end

  describe "reply links" do
    setup %{project: project, sender: sender} do
      contact = insert!(:contact, project_id: project.id)
      {event, [p]} = invite!(event!(project), [contact], sender)
      %{event: event, participant: p}
    end

    test "valid link returns the participant", %{participant: p} do
      hmac = Events.reply_link_hmac(p.id, p.link_version)
      assert {:ok, %{id: id}} = Events.verify_reply_link(p.id, to_string(p.link_version), hmac)
      assert id == p.id
    end

    test "tampered or revoked links are rejected", %{participant: p} do
      hmac = Events.reply_link_hmac(p.id, p.link_version)
      assert :error = Events.verify_reply_link(p.id, to_string(p.link_version), hmac <> "x")
      assert :error = Events.verify_reply_link(p.id, "2", hmac)

      {:ok, p2} = Events.revoke_reply_link(p, {:user, 1})
      assert p2.link_version == 2
      assert :error = Events.verify_reply_link(p.id, "1", hmac)

      new_hmac = Events.reply_link_hmac(p.id, 2)
      assert {:ok, _} = Events.verify_reply_link(p.id, "2", new_hmac)
    end

    test "garbage ids are rejected" do
      assert :error = Events.verify_reply_link("nope", "1", "abc")
    end

    test "reply URL contains id, version and HMAC", %{participant: p} do
      url = Events.reply_url(p)
      assert url =~ "/e/#{p.id}/1/"
    end
  end

  describe "updates and cancellation" do
    test "changing time bumps the version; updates are sent on request", %{
      project: project,
      sender: sender
    } do
      contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
      {event, [p1, _p2]} = invite!(event!(project), contacts, sender)
      {:ok, _} = Events.reply(p1, :decline)

      {:ok, event} = Events.update_event(event, %{"starts_at" => future(96)}, :system)
      assert event.version == 2

      {:ok, event2} = Events.update_event(event, %{"description" => "More text"}, :system)
      assert event2.version == 2

      assert {:ok, 1} = Events.send_updates(event2, :system)
      assert {:ok, 0} = Events.send_updates(event2, :system)
    end

    test "cancelling notifies everyone who did not decline", %{project: project, sender: sender} do
      contacts = insert_n!(:contact, 3, fn _ -> [project_id: project.id] end)
      {event, [p1 | _]} = invite!(event!(project), contacts, sender)
      {:ok, _} = Events.reply(p1, :decline)

      {:ok, event} = Events.cancel_event(event, {:user, 1})
      assert event.state == :cancelled

      assert 2 ==
               from(n in Notification, where: n.kind == :cancellation)
               |> Repo.aggregate(:count)
    end

    test "changes from an outdated copy use the current version", %{project: project} do
      stale = event!(project)

      {:ok, first} = Events.update_event(stale, %{"starts_at" => future(96)}, :system)
      assert first.version == 2

      {:ok, second} = Events.update_event(stale, %{"location" => "Town hall"}, :system)
      assert second.version == 3

      assert [{"1", "2"}, {"2", "3"}] ==
               Events.get_audit_entries(stale)
               |> Enum.filter(&(&1.action == "event_updated"))
               |> Enum.map(&{&1.old_state, &1.new_state})
               |> Enum.sort()
    end

    test "an outdated copy cannot change, cancel or update a cancelled event", %{
      project: project,
      sender: sender
    } do
      contacts = insert_n!(:contact, 2, fn _ -> [project_id: project.id] end)
      {stale, _} = invite!(event!(project), contacts, sender)

      {:ok, _} = Events.cancel_event(stale, :system)

      assert {:error, :event_closed} = Events.update_event(stale, %{"title" => "New"}, :system)
      assert {:error, :event_closed} = Events.cancel_event(stale, :system)
      assert {:error, :event_closed} = Events.send_updates(stale, :system)

      assert {:error, :event_closed} = Events.send_invitations(stale, :system)
      assert {:error, :event_closed} = Events.add_participants(stale, [], :system)

      event = Repo.get!(Event, stale.id)
      assert event.title == "Monthly meeting"
      assert event.state == :cancelled

      assert 2 ==
               from(n in Notification, where: n.kind == :cancellation)
               |> Repo.aggregate(:count)
    end

    test "only drafts without invitations can be deleted", %{project: project, sender: sender} do
      contact = insert!(:contact, project_id: project.id)
      assert {:ok, _} = Events.delete_event(event!(project))

      draft = event!(project)
      {event, _} = invite!(draft, [contact], sender)
      assert {:error, :invitations_sent} = Events.delete_event(event)
      assert {:error, :invitations_sent} = Events.delete_event(draft)
    end
  end

  describe "attendance" do
    test "set, change and clear attendance with audit entries", %{
      project: project,
      sender: sender
    } do
      contact = insert!(:contact, project_id: project.id)
      {event, [p]} = invite!(event!(project), [contact], sender)
      actor = {:user, "u1"}

      assert {:ok, %Participant{attendance: :present} = p} =
               Events.set_attendance(p, :present, actor)

      assert {:ok, %Participant{attendance: :present}} = Events.set_attendance(p, :present, actor)

      assert {:ok, %Participant{attendance: :excused} = p} =
               Events.set_attendance(p, :excused, actor)

      assert {:ok, %Participant{attendance: nil}} = Events.set_attendance(p, nil, actor)

      entries =
        event
        |> Events.get_audit_entries()
        |> Enum.filter(&(&1.action == "attendance"))
        |> Enum.map(&{&1.old_state, &1.new_state, &1.actor_type})

      assert length(entries) == 3
      assert {nil, "present", :user} in entries
      assert {"present", "excused", :user} in entries
      assert {"excused", nil, :user} in entries

      # The reply is not touched
      assert Events.get_participant(p.id).state == p.state
    end

    test "invalid values and removed participants are rejected", %{
      project: project,
      sender: sender
    } do
      contact = insert!(:contact, project_id: project.id)
      {_event, [p]} = invite!(event!(project), [contact], sender)

      assert {:error, :invalid_attendance} = Events.set_attendance(p, :maybe, {:user, "u1"})

      Repo.delete!(contact)
      p = Events.get_participant(p.id)
      assert {:error, :removed} = Events.set_attendance(p, :present, {:user, "u1"})
    end

    test "list puts expected participants first and counts values", %{
      project: project,
      sender: sender
    } do
      zoe = insert!(:contact, project_id: project.id, first_name: "Zoé", last_name: "Arend")
      bob = insert!(:contact, project_id: project.id, first_name: "Bob", last_name: "Weber")
      ann = insert!(:contact, project_id: project.id, first_name: "Ann", last_name: "Muller")
      {event, participants} = invite!(event!(project), [zoe, bob, ann], sender)

      by_contact = Map.new(participants, &{&1.contact_id, &1})
      {:ok, _} = Events.reply(by_contact[bob.id], :accept)
      {:ok, _} = Events.reply(by_contact[zoe.id], :decline)

      assert ["Weber", "Arend", "Muller"] =
               Enum.map(Events.attendance_list(event), & &1.contact.last_name)

      {:ok, _} = Events.set_attendance(by_contact[bob.id], :present, {:user, "u1"})
      {:ok, _} = Events.set_attendance(by_contact[ann.id], :absent, {:user, "u1"})
      assert %{present: 1, absent: 1, excused: 0} = Events.attendance_counts(event)

      Repo.delete!(ann)
      assert %{present: 1, absent: 0, excused: 0} = Events.attendance_counts(event)
      assert length(Events.attendance_list(event)) == 2
    end
  end

  describe "participants_csv/1" do
    test "exports replies and neutralises spreadsheet formulas", %{
      project: project,
      sender: sender
    } do
      contact =
        insert!(:contact,
          project_id: project.id,
          first_name: "=HYPERLINK(1)",
          last_name: "Doe, Jr."
        )

      {event, [p]} = invite!(event!(project, %{"reply_mode" => "opt_out"}), [contact], sender)
      assert p.state == :planned

      csv = Events.participants_csv(event)
      [header, row] = String.split(csv, "\r\n", trim: true)
      assert header == "email,first_name,last_name,reply,replied_at,replied_by,attendance"
      assert row =~ "'=HYPERLINK(1)"
      assert row =~ ~s("Doe, Jr.")
      assert row =~ ",planned,"
      refute row =~ "accepted"
    end
  end
end
