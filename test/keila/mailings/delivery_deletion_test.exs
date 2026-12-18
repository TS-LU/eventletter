defmodule Keila.Mailings.DeliveryDeletionTest do
  # Two database connections are needed to see the lock, so this test works
  # outside of the sandbox and removes its data itself.
  use ExUnit.Case, async: false

  import Keila.Factory

  alias Ecto.Adapters.SQL.Sandbox
  alias Keila.{Contacts, Repo}
  alias Keila.Mailings.DeliveryWorker

  setup do
    :ok = Sandbox.checkout(Repo, sandbox: false)

    group = insert!(:group)
    project = insert!(:project, group: group)
    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    campaign = insert!(:mailings_campaign, project_id: project.id, sender_id: sender.id)
    contact = insert!(:contact, project_id: project.id)

    message =
      insert!(:message,
        project_id: project.id,
        sender_id: sender.id,
        campaign_id: campaign.id,
        contact_id: contact.id,
        recipient_email: contact.email,
        status: :queued
      )

    on_exit(fn ->
      :ok = Sandbox.checkout(Repo, sandbox: false)
      Repo.delete!(group)
      Sandbox.checkin(Repo)
    end)

    %{contact: contact, message: message}
  end

  test "nothing is sent while the contact is being deleted", context do
    %{contact: contact, message: message} = context
    test = self()

    # The deletion stays open until the test lets it commit.
    deletion =
      Task.async(fn ->
        :ok = Sandbox.checkout(Repo, sandbox: false)

        Repo.transaction(fn ->
          :ok = Contacts.delete_contact(contact.id)
          send(test, :deleting)

          receive do
            :commit -> :ok
          end
        end)
      end)

    assert_receive :deleting, 5_000

    delivery =
      Task.async(fn ->
        :ok = Sandbox.checkout(Repo, sandbox: false)
        result = DeliveryWorker.perform(%Oban.Job{args: %{"message_id" => message.id}})
        {result, Process.info(self(), :messages)}
      end)

    refute Task.yield(delivery, 500)
    send(deletion.pid, :commit)
    Task.await(deletion)

    assert {{:cancel, :recipient_changed}, {:messages, messages}} = Task.await(delivery)
    refute Enum.any?(messages, &match?({:email, _}, &1))
  end
end
