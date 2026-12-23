defmodule Keila.Events.NotificationWorker do
  @moduledoc """
  Builds and hands over one event email (outbox row) to Keila's
  transactional message pipeline.

  Just before sending, the worker checks that the notification is still
  pending, the event is still in a state that allows this kind of email, the
  event version is current (for updates) and the participant still qualifies.
  Otherwise the notification is marked `:skipped`.
  """
  use Oban.Worker, queue: :system_mailer, max_attempts: 5

  use Keila.Repo
  import Ecto.Query

  alias Keila.Events

  alias Keila.Events.{
    CalendarFile,
    EmailMessage,
    Event,
    EventMessage,
    EventMessages,
    Notification,
    Participant
  }

  alias Keila.Mailings.TransactionalMessage

  @impl true
  def perform(%Oban.Job{args: %{"notification_id" => id}} = job) do
    # Eventletter: during maintenance no mail goes out, the job waits
    if Keila.Operations.Maintenance.enabled?(), do: {:snooze, 300}, else: do_perform(id, job)
  end

  defp do_perform(id, job) do
    Repo.transaction(fn ->
      case lock_notification(id) do
        %Notification{state: :pending} = notification ->
          result = process(notification)

          if match?({:error, _}, result) and job.attempt >= job.max_attempts do
            mark(notification, :failed)
          end

          result

        _ ->
          :ok
      end
    end)
    |> case do
      {:ok, :ok} -> :ok
      {:ok, {:error, reason}} -> {:error, reason}
      {:error, reason} -> {:error, reason}
    end
  end

  defp lock_notification(id) do
    from(n in Notification, where: n.id == ^id, lock: "FOR UPDATE SKIP LOCKED")
    |> Repo.one()
  end

  defp process(notification) do
    event = Repo.get!(Event, notification.event_id)
    participant = Participant |> Repo.get!(notification.participant_id) |> Repo.preload(:contact)

    case qualifies?(notification, event, participant) do
      true -> deliver(notification, event, participant)
      false -> mark(notification, :skipped)
    end
  end

  defp qualifies?(%Notification{kind: kind} = notification, event, participant) do
    contact_ok? = participant.contact && participant.contact.status == :active

    event_ok? =
      case kind do
        :cancellation ->
          event.state == :cancelled or
            (event.state == :archived and not is_nil(event.cancelled_at))

        :update ->
          event.state == :published and event.version == notification.event_version

        :reminder ->
          event.state == :published and not Event.ended?(event)

        :message ->
          event.state == :published

        _ ->
          event.state == :published
      end

    participant_ok? =
      case kind do
        :cancellation ->
          participant.state != :declined

        :promoted ->
          participant.state == :accepted

        # ADR 0009: a message goes to whoever is still in its group.
        :message ->
          case event_message(notification) do
            %EventMessage{} = message ->
              participant.state != :cancelled_by_organiser and
                EventMessages.in_group?(event, participant, message)

            nil ->
              false
          end

        _ ->
          participant.state not in [:declined, :cancelled_by_organiser]
      end

    !!(contact_ok? && event_ok? && participant_ok? &&
         Keila.Events.Reminders.still_applies?(notification, participant, event))
  end

  defp deliver(notification, event, participant) do
    {kind, attachments} =
      case notification.kind do
        :message ->
          message = event_message(notification)
          {{:message, message}, EventMessages.files(message)}

        kind when kind in [:confirmation, :cancellation] ->
          {kind, []}

        kind ->
          {kind, Events.get_event_attachments(event)}
      end

    {params, content} = EmailMessage.params(kind, event, participant, attachments)

    case TransactionalMessage.deliver(event.project_id, params) do
      {:ok, message} ->
        # Keila derives the text part from HTML as one line; use the
        # properly formatted text version instead. The unsubscribe link
        # needs the message id, so it is filled in now.
        unsubscribe_link = Keila.Mailings.get_unsubscribe_link(event.project_id, message.id)

        message
        |> Ecto.Changeset.change(
          text_body: content.text_body,
          html_body:
            String.replace(
              message.html_body,
              EmailMessage.unsubscribe_placeholder(),
              unsubscribe_link
            )
        )
        |> Repo.update!()

        case kind do
          {:message, event_message} ->
            EventMessages.attach_files(message, event_message)

          kind when kind in [:invitation, :update, :reminder, :promoted] ->
            Events.attach_event_files(message, event)

          _ ->
            :ok
        end

        CalendarFile.attach(message, kind, event, participant)

        notification
        |> Ecto.Changeset.change(
          state: :sent,
          message_id: message.id,
          sent_at: DateTime.utc_now() |> DateTime.truncate(:second),
          attempts: notification.attempts + 1
        )
        |> Repo.update!()

        :ok

      {:error, reason} when reason in [:sender_not_found, :contact_not_found] ->
        mark(notification, :failed)

      {:error, reason} ->
        notification
        |> Ecto.Changeset.change(attempts: notification.attempts + 1)
        |> Repo.update!()

        {:error, reason}
    end
  end

  defp event_message(%Notification{event_message_id: nil}), do: nil
  defp event_message(%Notification{event_message_id: id}), do: Repo.get(EventMessage, id)

  defp mark(notification, state) do
    notification |> Ecto.Changeset.change(state: state) |> Repo.update!()
    :ok
  end
end
