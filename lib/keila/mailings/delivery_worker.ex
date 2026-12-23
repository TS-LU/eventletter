defmodule Keila.Mailings.DeliveryWorker do
  use Oban.Worker,
    queue: :mailer,
    unique: [
      period: :infinity,
      states: [:available, :scheduled, :executing],
      fields: [:args],
      keys: [:message_id]
    ]

  use Keila.Repo
  require Logger
  import Ecto.Query
  alias Keila.EmailAddress
  alias Keila.EmailHeader
  alias Keila.Contacts.Contact
  alias Keila.Mailings.Message

  @impl true
  def perform(%Oban.Job{args: %{"message_id" => id}}) do
    # Eventletter: held sending puts the message back (ADR 0036)
    if Keila.Operations.Sending.held?(), do: put_back(id), else: deliver(id)
  end

  defp put_back(id) do
    from(m in Message, where: m.id == ^id and m.status == :queued)
    |> Repo.update_all(set: [status: :ready, queued_at: nil])

    {:cancel, :sending_held}
  end

  defp deliver(id) do
    message =
      from(m in Message,
        where: m.id == ^id and m.status == :queued,
        preload: [:contact, sender: :shared_sender]
      )
      |> Keila.Repo.one()

    with :ok <- ensure_message(message),
         :ok <- ensure_sender(message.sender),
         # Eventletter: the contact may have changed since the message was queued
         :ok <- ensure_recipient(message),
         # Eventletter: the link of an anonymous poll is not stored
         {:ok, filled} <- Keila.Polls.AnswerLink.fill(message),
         # Eventletter: neither is that of an answer to an open poll
         {:ok, filled} <- Keila.Polls.OpenAnswerLink.fill(filled),
         {:ok, email} <- email_from_message(filled),
         # Eventletter: the contact may have been deleted while the email was built
         :ok <- ensure_still_queued(message) do
      Keila.Mailer.deliver_with_sender(email, message.sender)
    end
    |> then(fn result -> handle_result(result, message) end)
  rescue
    e ->
      set_message_failed(%Message{id: id})

      Logger.error(
        "DeliveryWorker: Unhandled exception for message #{id}: #{Exception.message(e)}"
      )

      {:cancel, :exception}
  end

  defp ensure_message(%Message{}), do: :ok
  defp ensure_message(_), do: {:error, :not_found}

  defp ensure_sender(%Keila.Mailings.Sender{}), do: :ok
  defp ensure_sender(_), do: {:error, :no_sender}

  # Eventletter: deleting a contact locks it and marks its waiting messages as
  # failed. The share lock waits for a deletion that is already running and is
  # released before the email is sent.
  defp ensure_still_queued(%{id: id, contact_id: contact_id}) do
    {:ok, queued?} =
      Repo.transaction(fn ->
        if contact_id do
          from(c in Contact, where: c.id == ^contact_id, lock: "FOR SHARE", select: c.id)
          |> Repo.one()
        end

        Repo.exists?(from(m in Message, where: m.id == ^id and m.status == :queued))
      end)

    if queued?, do: :ok, else: {:error, :recipient_changed}
  end

  # Eventletter: recheck campaign and participant mail just before delivery.
  defp ensure_recipient(%{contact: %{status: :active} = contact} = message) do
    if String.downcase(contact.email) == String.downcase(message.recipient_email || ""),
      do: :ok,
      else: changed_recipient(message)
  end

  defp ensure_recipient(message), do: changed_recipient(message)

  defp changed_recipient(%{campaign_id: nil, id: id}) do
    if Keila.Delivery.participant_message?(id), do: {:error, :recipient_changed}, else: :ok
  end

  defp changed_recipient(_message), do: {:error, :recipient_changed}

  defp email_from_message(message) do
    Swoosh.Email.new()
    |> Swoosh.Email.to({message.recipient_name, message.recipient_email})
    |> Swoosh.Email.subject(message.subject)
    |> Swoosh.Email.text_body(message.text_body)
    |> Swoosh.Email.html_body(message.html_body)
    |> put_cc(message.cc)
    |> put_bcc(message.bcc)
    |> put_headers(message)
    |> put_attachments(message)
  rescue
    _e in ArgumentError ->
      {:error, :invalid_contact}
  end

  # Files from `message_attachments` (ADR 0003), e.g. the agenda of a meeting.
  # A missing file fails the delivery instead of sending an incomplete message.
  defp put_attachments(email, message) do
    case Keila.Events.message_attachments(message.id) do
      # `Swoosh.Email.attachment/2` prepends, so add in reverse to keep the order.
      {:ok, attachments} ->
        {:ok,
         attachments |> Enum.reverse() |> Enum.reduce(email, &Swoosh.Email.attachment(&2, &1))}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp put_cc(email, addresses) do
    case EmailAddress.to_swoosh_recipients(addresses) do
      {:ok, recipients} -> Swoosh.Email.cc(email, recipients)
      :error -> email
    end
  end

  defp put_bcc(email, addresses) do
    case EmailAddress.to_swoosh_recipients(addresses) do
      {:ok, recipients} -> Swoosh.Email.bcc(email, recipients)
      :error -> email
    end
  end

  defp put_headers(email, message) do
    email
    # Eventletter: id header to match returned emails (Keila.Delivery)
    |> Keila.Delivery.put_header(message)
    |> put_custom_headers(message)
    |> maybe_put_list_unsubscribe(message)
    |> maybe_put_list_unsubscribe_post()
    |> maybe_put_bulk_header(message)
  end

  defp put_custom_headers(email, message) do
    Enum.reduce(message.headers || %{}, email, fn {name, value}, acc ->
      case EmailHeader.validate(name, value) do
        :ok ->
          Swoosh.Email.header(acc, name, value)

        {:error, reason} ->
          Logger.warning("Dropping invalid custom header on message #{message.id}: #{reason}")
          acc
      end
    end)
  end

  # TODO: When automations are implemented, this function should also return true for
  # messages from automations
  defp maybe_put_list_unsubscribe(email, message) do
    requires_unsubscribe_header? =
      not is_nil(message.contact_id) and
        not (is_nil(message.campaign_id) and
               is_nil(message.form_id) and
               is_nil(message.form_params_id))

    if requires_unsubscribe_header? and not has_header?(email, "List-Unsubscribe") do
      value = "<#{Keila.Mailings.get_unsubscribe_link(message.project_id, message.id)}>"
      Swoosh.Email.header(email, "List-Unsubscribe", value)
    else
      email
    end
  end

  defp maybe_put_list_unsubscribe_post(email) do
    https? = match?("<https://" <> _, get_header(email, "List-Unsubscribe"))

    if https? and not has_header?(email, "List-Unsubscribe-Post") do
      Swoosh.Email.header(email, "List-Unsubscribe-Post", "List-Unsubscribe=One-Click")
    else
      email
    end
  end

  defp maybe_put_bulk_header(email, %{campaign_id: campaign_id}) when not is_nil(campaign_id) do
    if Application.get_env(:keila, Keila.Mailings)[:enable_precedence_header] do
      Swoosh.Email.header(email, "Precedence", "Bulk")
    else
      email
    end
  end

  defp maybe_put_bulk_header(email, _message), do: email

  defp has_header?(email, key) do
    key = String.downcase(key)
    Enum.any?(email.headers, fn {existing, _value} -> String.downcase(existing) == key end)
  end

  defp get_header(email, key) do
    key = String.downcase(key)

    Enum.find_value(email.headers, fn {existing, value} ->
      if String.downcase(existing) == key, do: value
    end)
  end

  # Email was sent successfully
  defp handle_result({:ok, raw_receipt}, message) do
    receipt = get_receipt(raw_receipt)
    set_message_sent(message, receipt)

    :ok
  end

  # Eventletter: not sent, the contact is left as it is
  defp handle_result({:error, :recipient_changed}, message) do
    set_message_failed(message)

    {:cancel, :recipient_changed}
  end

  # Invalid contact (e.g. unsubscribed or deleted)
  defp handle_result({:error, :invalid_contact}, message) do
    Repo.transaction(fn ->
      message
      |> tap(&set_message_failed/1)
      |> tap(&maybe_set_contact_unreachable/1)
    end)

    {:cancel, :invalid_contact}
  end

  # Invalid email address (returned by Keila.Mailer)
  defp handle_result({:error, :invalid_email}, message) do
    Repo.transaction(fn ->
      message
      |> tap(&set_message_failed/1)
      |> tap(&maybe_set_contact_unreachable/1)
    end)

    {:cancel, :invalid_email}
  end

  # Message not found (e.g. deleted or already processed)
  defp handle_result({:error, :not_found}, nil), do: {:cancel, :not_found}

  # Sender not found
  defp handle_result({:error, :no_sender}, nil), do: {:cancel, :no_sender}

  # Another error occurred.
  defp handle_result({:error, reason}, message) do
    # Eventletter: a 4xx reply of the mail server is tried again later
    if Keila.Mailings.DeliveryRetry.temporary?(reason) and
         Keila.Mailings.DeliveryRetry.retry_later(message) == :ok do
      :ok
    else
      give_up(reason, message)
    end
  end

  defp give_up(reason, message) do
    # Eventletter: no address and no answer of the server in the log
    Logger.warning(
      "DeliveryWorker: Failed sending message #{message.id} of campaign #{message.campaign_id}: #{reason_kind(reason)}"
    )

    set_message_failed(message)

    {:cancel, reason}
  end

  # Eventletter: the kind of an error without its details
  defp reason_kind(reason) when is_atom(reason), do: Atom.to_string(reason)

  defp reason_kind(reason) when is_tuple(reason) and tuple_size(reason) > 0,
    do: reason_kind(elem(reason, 0))

  defp reason_kind(_reason), do: "error"

  defp set_message_sent(message, receipt) do
    from(m in Message,
      where: m.id == ^message.id,
      update: [
        set: [
          sent_at: fragment("NOW()"),
          status: :sent,
          receipt: ^receipt,
          updated_at: fragment("NOW()")
        ]
      ]
    )
    |> Repo.update_all([])
  end

  defp set_message_failed(message) do
    from(m in Message,
      where: m.id == ^message.id,
      update: [
        set: [
          status: :failed,
          failed_at: fragment("NOW()"),
          updated_at: fragment("NOW()")
        ]
      ]
    )
    |> Repo.update_all([])
  end

  defp maybe_set_contact_unreachable(%{contact_id: contact_id}) when not is_nil(contact_id) do
    from(c in Contact,
      # Eventletter: an unsubscribed contact stays unsubscribed
      where: c.id == ^contact_id and c.status == :active,
      update: [
        set: [
          status: :unreachable,
          updated_at: fragment("NOW()")
        ]
      ]
    )
    |> Repo.update_all([])
  end

  defp maybe_set_contact_unreachable(_other), do: :ok

  defp get_receipt(%{id: receipt}), do: receipt
  defp get_receipt(receipt) when is_binary(receipt), do: receipt
  defp get_receipt(_), do: nil
end
