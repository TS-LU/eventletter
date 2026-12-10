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
  alias Keila.Events.{Emails, Event, Notification, Participant}
  alias Keila.Mailings.TransactionalMessage

  # Replaced by the real link once the message (and its id) exists.
  @unsubscribe_placeholder "https://unsubscribe.invalid/eventletter-placeholder"

  @impl true
  def perform(%Oban.Job{args: %{"notification_id" => id}}) do
    Repo.transaction(fn ->
      case lock_notification(id) do
        %Notification{state: :pending} = notification -> process(notification)
        _ -> :ok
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
        :cancellation -> event.state == :cancelled
        :update -> event.state == :published and event.version == notification.event_version
        :reminder -> event.state == :published and not Event.ended?(event)
        _ -> event.state == :published
      end

    participant_ok? =
      case kind do
        :cancellation -> participant.state != :declined
        _ -> participant.state not in [:declined, :cancelled_by_organiser]
      end

    !!(contact_ok? && event_ok? && participant_ok? &&
         Keila.Events.Reminders.still_applies?(notification, participant))
  end

  defp deliver(notification, event, participant) do
    attachments = Events.get_event_attachments(event)
    template = event_template(event)
    colors = if template, do: Emails.template_colors(template.assigns), else: %{}
    content = Emails.build(notification.kind, event, participant, attachments, colors)

    case TransactionalMessage.deliver(
           event.project_id,
           message_params(notification.kind, event, template, participant, content)
         ) do
      {:ok, message} ->
        # Keila derives the text part from HTML as one line; use the
        # properly formatted text version instead. The unsubscribe link
        # needs the message id, so it is filled in now.
        unsubscribe_link = Keila.Mailings.get_unsubscribe_link(event.project_id, message.id)

        message
        |> Ecto.Changeset.change(
          text_body: content.text_body,
          html_body: String.replace(message.html_body, @unsubscribe_placeholder, unsubscribe_link)
        )
        |> Repo.update!()

        if notification.kind in [:invitation, :update, :reminder],
          do: Events.attach_event_files(message, event)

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

  # The finished texts go in as assigns, so organiser content is never
  # parsed as Liquid (see Keila.Events.Emails). With a Keila HTML template,
  # the content goes into its slots (see `Emails.slot_names/0`) and the
  # template gets the assigns `signatur` and `unsubscribe_link`.
  defp message_params(notification_kind, event, template, participant, content) do
    base = %{
      "type" => "html",
      "sender_id" => event.sender_id,
      "contact_id" => participant.contact_id,
      "subject" => "{{ subject }}"
    }

    case template do
      nil ->
        Map.merge(base, %{
          "html_body" => "{{ body }}",
          "assigns" => %{"subject" => content.subject, "body" => content.html_body}
        })

      template ->
        slots = template_slots(template, content)

        Map.merge(base, %{
          "template_id" => template.id,
          "html_content" => Map.new(slots, fn {name, _} -> {name, "{{ slot_#{name} }}"} end),
          "assigns" =>
            slots
            |> Map.new(fn {name, html} -> {"slot_" <> name, html} end)
            |> Map.merge(%{
              "subject" => content.subject,
              "signatur" => event.signatur || "",
              "event" => %{"access_code" => template_access_code(event, notification_kind)},
              "unsubscribe_link" => @unsubscribe_placeholder
            })
        })
    end
  end

  # ADR 0003: `{{ event.access_code }}`, unless the code is left out of emails.
  defp template_access_code(%Event{access_code_in_emails: false}, _kind), do: nil
  defp template_access_code(_event, :cancellation), do: nil
  defp template_access_code(%Event{access_code: code}, _kind), do: code

  defp event_template(%Event{template_id: nil}), do: nil

  defp event_template(%Event{} = event) do
    case Keila.Templates.get_project_template(event.project_id, event.template_id) do
      %{type: :html} = template -> template
      _other -> nil
    end
  end

  # Content of slots the template does not declare goes into `main`. Without
  # any of the extra slots, `main` gets the whole content in its usual order.
  defp template_slots(template, content) do
    declared =
      template.html_body
      |> Keila.Templates.ContentSlots.get_content_slots(mode: :html)
      |> MapSet.new(& &1.name)

    extra = Enum.filter(Emails.slot_names() -- ["main"], &MapSet.member?(declared, &1))

    if extra == [] do
      %{"main" => content.html_content}
    else
      # Declared slots without content stay empty instead of showing the
      # template's default content.
      own = Map.new(extra, &{&1, Map.get(content.html_slots, &1, "")})

      main =
        Emails.slot_names()
        |> Enum.reject(&(&1 in extra))
        |> Enum.map(&Map.get(content.html_slots, &1))
        |> Enum.reject(&is_nil/1)
        |> Enum.join("\n")

      Map.put(own, "main", main)
    end
  end

  defp mark(notification, state) do
    notification |> Ecto.Changeset.change(state: state) |> Repo.update!()
    :ok
  end
end
