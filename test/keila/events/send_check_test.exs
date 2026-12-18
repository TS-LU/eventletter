defmodule Keila.Events.SendCheckTest do
  use Keila.DataCase, async: true

  alias Keila.Events
  alias Keila.Events.SendCheck

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    sender = insert!(:mailings_sender, project_id: project.id)

    {:ok, event} =
      Events.create_event(project.id, %{
        "title" => "General assembly",
        "starts_at" => ~U[2099-05-04 18:00:00Z],
        "time_zone" => "Europe/Luxembourg",
        "reply_mode" => "opt_in",
        "sender_id" => sender.id,
        "language" => "de"
      })

    contacts =
      for {first, last} <- [
            {"Anna", "Becker"},
            {"Ben", "Klein"},
            {"Chloé", "Martin"},
            {"David", "Weber"}
          ] do
        insert!(:contact, project_id: project.id, first_name: first, last_name: last)
      end

    {:ok, 4} =
      Events.add_participants(event, Enum.map(contacts, & &1.id), :system, source: "Board")

    %{event: event, sender: sender}
  end

  defp result(check, key), do: Enum.find(check.checks, &(&1.key == key)).result

  test "counts recipients and names three of them, the segment, sender and language", %{
    event: event,
    sender: sender
  } do
    check = SendCheck.build(event, :invitation)
    assert check.count == 4
    assert check.samples == ["Anna Becker", "Ben Klein", "Chloé Martin"]
    assert check.sources == ["Board"]
    assert check.sender == sender.from_email
    assert check.language == "de"
    assert SendCheck.sendable?(check)
    refute SendCheck.warnings?(check)
    assert is_nil(check.previous)
  end

  test "a missing sender or a start in the past stops the sending", %{event: event} do
    {:ok, event} = Events.update_event(event, %{"sender_id" => nil}, :system)
    check = SendCheck.build(event, :invitation)
    assert result(check, :sender) == :error
    refute SendCheck.sendable?(check)

    check = SendCheck.build(event, :invitation, ~U[2100-01-01 00:00:00Z])
    assert result(check, :start_in_future) == :error
  end

  test "a text that mentions an attachment without a file is a warning", %{event: event} do
    {:ok, event} =
      Events.update_event(
        event,
        %{"invitation_text" => "Die Tagesordnung ist im Anhang."},
        :system
      )

    check = SendCheck.build(event, :invitation)
    assert result(check, :attachments) == :warning
    assert SendCheck.sendable?(check)
    refute SendCheck.allowed?(check, false)
    assert SendCheck.allowed?(check, true)
  end

  test "announcements of two words count only as a whole" do
    assert SendCheck.mentions_attachment?(["Voir la pièce jointe."])
    assert SendCheck.mentions_attachment?(["Le programme est en annexe."])

    refute SendCheck.mentions_attachment?(["Wir treffen uns im Vereinsheim."])
    refute SendCheck.mentions_attachment?(["Rendez-vous en ville, une pièce de théâtre."])
  end

  test "confirmed registrations do not inflate the invitation count", %{event: event} do
    [participant | _] = Events.get_event_participants(event)
    Events.send_confirmation(event, participant)
    assert SendCheck.build(event, :invitation).count == 3
    assert {:ok, 3} = Events.send_invitations(event, :system)
  end

  test "after sending, the check reports the previous sending and has nobody left", %{
    event: event
  } do
    {:ok, 4} = Events.send_invitations(event, :system)
    event = Events.get_event(event.id)

    check = SendCheck.build(event, :invitation)
    assert check.count == 0
    assert %{count: 4} = check.previous
    assert result(check, :recipients) == :error

    update = SendCheck.build(event, :update)
    assert update.count == 4
    assert is_nil(update.previous)
  end
end
