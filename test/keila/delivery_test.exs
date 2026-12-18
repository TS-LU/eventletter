defmodule Keila.DeliveryTest do
  use Keila.DataCase, async: true
  use Oban.Testing, repo: Keila.Repo

  import Keila.EventsTestHelper

  alias Keila.Events
  alias Keila.Events.{Notification, NotificationWorker}
  alias Keila.Mailings.Message

  setup do
    user = insert!(:user)
    account = insert!(:account, group: insert!(:group))
    Keila.Accounts.set_user_account(user.id, account.id)
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  defp run_all(event_id) do
    from(n in Notification, where: n.event_id == ^event_id and n.state == :pending)
    |> Repo.all()
    |> Enum.each(&perform_job(NotificationWorker, %{"notification_id" => &1.id}))
  end

  defp message_of(participant) do
    notification = Repo.one!(from(n in Notification, where: n.participant_id == ^participant.id))
    Repo.get!(Message, notification.message_id)
  end

  defp statuses(event) do
    Events.delivery_statuses(event, Events.get_event_participants(event))
  end

  test "an event invitation stops after unsubscription", %{project: project} do
    {event, [participant]} = published_event!(project)
    run_all(event.id)
    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    message = message_of(participant)
    message |> Ecto.Changeset.change(status: :queued, sender_id: sender.id) |> Repo.update!()
    Keila.Contacts.update_contact_status(participant.contact_id, :unsubscribed)

    assert {:cancel, :recipient_changed} =
             perform_job(Keila.Mailings.DeliveryWorker, %{"message_id" => message.id})

    refute_received {:email, _}
  end

  test "every email carries the id of its message", %{project: project} do
    {event, [participant]} = published_event!(project)
    run_all(event.id)

    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    message = message_of(participant)
    message |> Ecto.Changeset.change(status: :queued, sender_id: sender.id) |> Repo.update!()

    assert :ok = perform_job(Keila.Mailings.DeliveryWorker, %{"message_id" => message.id})

    assert_receive {:email, %Swoosh.Email{headers: headers}}
    assert headers["X-Eventletter-Message"] == to_string(message.id)
  end

  test "status per participant: waiting, sent, failed and bounced", %{project: project} do
    {event, [waiting, sent, failed, bounced]} = published_event!(project, 4)
    {event2, [none]} = published_event!(project)

    assert Enum.all?(Map.values(statuses(event)), &(&1 == :pending))
    assert %{} = statuses(event2)
    refute Map.has_key?(statuses(event2), waiting.id)

    run_all(event.id)
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    message_of(sent) |> Ecto.Changeset.change(status: :sent) |> Repo.update!()
    message_of(failed) |> Ecto.Changeset.change(status: :failed) |> Repo.update!()

    message_of(bounced)
    |> Ecto.Changeset.change(status: :sent, hard_bounce_received_at: now)
    |> Repo.update!()

    assert %{
             waiting.id => :pending,
             sent.id => :sent,
             failed.id => :failed,
             bounced.id => :failed
           } == statuses(event)

    # Without any email the status is empty.
    Repo.delete_all(from(n in Notification, where: n.participant_id == ^none.id))
    assert %{none.id => nil} == statuses(event2)
  end

  test "a recorded soft bounce marks the latest invitation as failed", %{project: project} do
    {event, [participant]} = published_event!(project)
    run_all(event.id)
    message = message_of(participant)

    message
    |> Ecto.Changeset.change(status: :sent, sent_at: DateTime.utc_now(:second))
    |> Repo.update!()

    assert :ok = Keila.Mailings.handle_message_soft_bounce(message.id, %{})
    assert statuses(event) == %{participant.id => :failed}
  end

  test "organisers mark and unmark a person by hand", %{project: project} do
    {event, [participant]} = published_event!(project)
    run_all(event.id)
    message_of(participant) |> Ecto.Changeset.change(status: :sent) |> Repo.update!()

    {:ok, marked} = Events.set_delivery_failed(participant, true, {:user, 1})
    assert marked.delivery_failed_at
    assert %{participant.id => :failed} == statuses(event)

    {:ok, unmarked} = Events.set_delivery_failed(marked, false, {:user, 1})
    assert is_nil(unmarked.delivery_failed_at)
    assert %{participant.id => :sent} == statuses(event)

    assert ["delivery_failed_cleared", "delivery_failed_marked"] ==
             event
             |> Events.get_audit_entries()
             |> Enum.map(& &1.action)
             |> Enum.filter(&String.starts_with?(&1, "delivery"))
             |> Enum.sort()
  end

  test "the statuses only use the emails of the event", %{project: project} do
    {event, [participant]} = published_event!(project)
    {other, _} = published_event!(project)
    run_all(event.id)
    run_all(other.id)

    message_of(participant) |> Ecto.Changeset.change(status: :failed) |> Repo.update!()

    assert Map.values(statuses(other)) == [:pending]
  end
end
