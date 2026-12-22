defmodule Keila.Polls.NotificationWorker do
  @moduledoc """
  Builds and hands over one date poll email (outbox row) to Keila's
  transactional message pipeline, like `Keila.Events.NotificationWorker`.

  Just before sending, the worker checks that the notification is still
  pending, the contact is active and the email still applies (see
  `Keila.Polls.Mailer.still_applies?/3`). Otherwise the notification is
  marked `:skipped`.
  """
  use Oban.Worker, queue: :system_mailer, max_attempts: 5

  use Keila.Repo
  import Ecto.Query

  alias Keila.Events.{EmailMessage, Emails}
  alias Keila.Mailings.TransactionalMessage
  alias Keila.Polls.{AnswerLink, Mailer, Notification, Participant, Poll}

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
    poll = Poll |> Repo.get!(notification.poll_id) |> Repo.preload(:options)
    participant = Participant |> Repo.get!(notification.participant_id) |> Repo.preload(:contact)

    if participant.contact && participant.contact.status == :active &&
         Mailer.still_applies?(notification, poll, participant) do
      deliver(notification, poll, participant)
    else
      mark(notification, :skipped)
    end
  end

  defp deliver(notification, poll, participant) do
    template = EmailMessage.template(poll)
    colors = if template, do: Emails.template_colors(template.assigns), else: %{}

    content =
      notification
      |> content(poll, participant, colors)
      |> Emails.with_closing(poll.project_id, template)
      |> AnswerLink.hide(poll, participant)

    params = EmailMessage.content_params(poll, template, participant.contact_id, content)

    case TransactionalMessage.deliver(poll.project_id, params) do
      {:ok, message} ->
        # Same as event emails: the formatted text part, and the unsubscribe
        # link once the message id is known.
        unsubscribe_link = Keila.Mailings.get_unsubscribe_link(poll.project_id, message.id)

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

        if notification.kind in [:date_fixed, :date_changed], do: attach_calendar(message, poll)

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

  defp content(%{kind: :shift_reminder} = notification, poll, participant, colors) do
    shifts = Mailer.reminder_shifts(notification, poll, participant)
    Keila.Polls.Emails.shift_reminder(poll, participant, shifts, colors)
  end

  defp content(notification, poll, participant, colors),
    do: Keila.Polls.Emails.build(notification.kind, poll, participant, colors)

  # The calendar file of the chosen date goes with the message itself.
  defp attach_calendar(message, poll) do
    case Keila.Polls.Ics.build(poll) do
      nil ->
        :ok

      ics ->
        %{
          message_id: message.id,
          data: ics,
          filename: Keila.Polls.Ics.filename(),
          content_type: "text/calendar"
        }
        |> Keila.Mailings.MessageAttachment.data_changeset()
        |> Repo.insert!()

        :ok
    end
  end

  defp mark(notification, state) do
    notification |> Ecto.Changeset.change(state: state) |> Repo.update!()
    :ok
  end
end
