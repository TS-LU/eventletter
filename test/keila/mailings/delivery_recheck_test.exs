defmodule Keila.Mailings.DeliveryRecheckTest do
  @moduledoc """
  The state of a contact can change between queueing and sending. It is checked
  again when the email is sent, and a block is never weakened afterwards.
  """

  # One test puts a trigger on `contacts`, which locks the table for others.
  use Keila.DataCase, async: false
  use Keila.Repo
  use Oban.Testing, repo: Keila.Repo

  alias Keila.{Contacts, Mailings}
  alias Keila.Mailings.{DeliveryWorker, Message}

  setup do
    project = insert!(:project, group: insert!(:group))
    sender = insert!(:mailings_sender, project_id: project.id, config: %{type: "test"})
    campaign = insert!(:mailings_campaign, project_id: project.id, sender_id: sender.id)
    contact = insert!(:contact, project_id: project.id, email: "person@example.org")

    %{project: project, sender: sender, campaign: campaign, contact: contact}
  end

  defp message(context, attrs \\ []) do
    insert!(
      :message,
      Keyword.merge(
        [
          project_id: context.project.id,
          sender_id: context.sender.id,
          campaign_id: context.campaign.id,
          contact_id: context.contact.id,
          recipient_email: context.contact.email,
          status: :queued
        ],
        attrs
      )
    )
  end

  defp deliver(message), do: perform_job(DeliveryWorker, %{"message_id" => message.id})

  defp refute_sent(message) do
    assert {:cancel, :recipient_changed} = deliver(message)
    refute_received {:email, _}
    assert Repo.reload!(message).status == :failed
  end

  test "an active contact gets the email", context do
    message = message(context)
    assert :ok = deliver(message)
    assert_received {:email, _}
    assert Repo.reload!(message).status == :sent
  end

  for status <- [:unsubscribed, :unreachable] do
    test "nothing is sent once the contact is #{status}", context do
      message = message(context)
      Contacts.update_contact_status(context.contact.id, unquote(status))

      refute_sent(message)
      assert Repo.reload!(context.contact).status == unquote(status)
    end
  end

  test "nothing is sent to a deleted contact", context do
    message = message(context)
    Repo.delete!(context.contact)

    refute_sent(message)
  end

  test "nothing is sent to a contact deleted while the email is built", context do
    message = message(context)
    id = context.contact.id
    handler = "delete-while-building-#{id}"
    on_exit(fn -> :telemetry.detach(handler) end)

    # The attachments are the last thing loaded for the email.
    :telemetry.attach(
      handler,
      [:keila, :repo, :query],
      fn _event, _measurements, metadata, _config ->
        if metadata.source == "message_attachments" do
          :telemetry.detach(handler)
          :ok = Contacts.delete_contact(id)
        end
      end,
      nil
    )

    refute_sent(message)
    refute Repo.get(Keila.Contacts.Contact, id)
  end

  test "nothing is sent to an address the contact no longer has", context do
    message = message(context)
    Repo.update!(Ecto.Changeset.change(context.contact, email: "new@example.org"))

    refute_sent(message)
    assert Repo.reload!(context.contact).status == :active
  end

  test "the address is compared without regard to case", context do
    message = message(context, recipient_email: "Person@Example.org")
    assert :ok = deliver(message)
  end

  test "an email outside of a campaign is sent as before", context do
    message = message(context, campaign_id: nil)
    Contacts.update_contact_status(context.contact.id, :unsubscribed)

    assert :ok = deliver(message)
    assert_received {:email, _}
  end

  for {name, fun} <- [
        hard_bounce: :handle_message_hard_bounce,
        soft_bounce: :handle_message_soft_bounce
      ] do
    test "a late #{name} leaves an unsubscribed contact unsubscribed", context do
      for _ <- 1..2 do
        message(context,
          status: :sent,
          sent_at: DateTime.utc_now(:second),
          soft_bounce_received_at: DateTime.utc_now(:second)
        )
      end

      sent = message(context, status: :sent, sent_at: DateTime.utc_now(:second))
      :ok = Mailings.unsubscribe_from_message(sent.id)
      :ok = apply(Mailings, unquote(fun), [sent.id, %{}])

      assert Repo.reload!(context.contact).status == :unsubscribed
    end
  end

  defp refuse_contact_update do
    Repo.query!("""
    CREATE FUNCTION refuse_contact_update() RETURNS trigger AS
    $$ BEGIN RAISE EXCEPTION 'refused'; END $$ LANGUAGE plpgsql
    """)

    Repo.query!("""
    CREATE TRIGGER refuse_contact_update BEFORE UPDATE ON contacts
    FOR EACH ROW EXECUTE FUNCTION refuse_contact_update()
    """)
  end

  for {fun, timestamp} <- [
        handle_message_hard_bounce: :hard_bounce_received_at,
        handle_message_soft_bounce: :soft_bounce_received_at
      ] do
    test "#{fun} can retry a failed contact update", context do
      now = DateTime.utc_now(:second)

      if unquote(fun) == :handle_message_soft_bounce do
        for _ <- 1..2 do
          message(context, status: :sent, sent_at: now, soft_bounce_received_at: now)
        end
      end

      sent = message(context, status: :sent, sent_at: now)
      refuse_contact_update()
      assert_raise Postgrex.Error, fn -> apply(Mailings, unquote(fun), [sent.id, %{}]) end
      Repo.query!("DROP TRIGGER refuse_contact_update ON contacts")

      assert is_nil(Map.fetch!(Repo.reload!(sent), unquote(timestamp)))
      assert :ok = apply(Mailings, unquote(fun), [sent.id, %{}])
      assert Repo.reload!(context.contact).status == :unreachable
    end
  end

  test "an unsubscribe is stored completely or not at all", context do
    sent = message(context, status: :sent)
    refuse_contact_update()

    assert_raise Postgrex.Error, fn -> Mailings.unsubscribe_from_message(sent.id) end
    Repo.query!("DROP TRIGGER refuse_contact_update ON contacts")

    assert is_nil(Repo.get!(Message, sent.id).unsubscribed_at)
    :ok = Mailings.unsubscribe_from_message(sent.id)
    assert Repo.reload!(context.contact).status == :unsubscribed
  end
end
