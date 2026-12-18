defmodule Keila.Events.EventMessages do
  @moduledoc """
  Messages from the organisers to a group of participants (ADR 0009, step 2).

  A message is written as a draft with subject, text and an optional PDF.
  The check page shows the number of recipients, a preview and a test email.
  Sending writes one `:message` notification per recipient into the event
  outbox, so rate limits, one email per person and unsubscribed contacts are
  handled like for every other event email. The dedupe key
  `message:<message>:<participant>` keeps a message from going out twice to
  the same person, and the sending is recorded in the change history.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.Events
  alias Keila.Events.{Attachment, Event, EventMessage, Notification, Participant, SendCheck}
  alias Keila.Events.SendCheck.Check

  @sample_size 3

  # Reply states that count as "coming" per reply mode (see Keila.Events).
  @coming_states %{
    opt_in: [:accepted],
    opt_out: [:planned, :accepted],
    explicit: [:accepted],
    open: [:accepted],
    info: []
  }

  # ---------------------------------------------------------------------------
  # Drafts
  # ---------------------------------------------------------------------------

  @doc "Messages of an event, newest first."
  @spec list_messages(Event.t()) :: [EventMessage.t()]
  def list_messages(%Event{id: event_id}) do
    from(m in EventMessage, where: m.event_id == ^event_id, order_by: [desc: m.id])
    |> Repo.all()
  end

  @doc "Returns a message of the event, or `nil`."
  @spec get_message(Event.t(), term()) :: EventMessage.t() | nil
  def get_message(%Event{id: event_id}, id) do
    Repo.get_by(EventMessage, id: id, event_id: event_id)
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc "A changeset for the message form."
  @spec change_message(EventMessage.t(), map()) :: Ecto.Changeset.t()
  def change_message(%EventMessage{} = message \\ %EventMessage{}, params \\ %{}),
    do: EventMessage.update_changeset(message, params)

  @doc """
  Creates a draft. `file` is `nil` or `%{path: path, filename: name}` of an
  uploaded PDF.
  """
  @spec create_message(Event.t(), map(), map() | nil) ::
          {:ok, EventMessage.t()} | {:error, Ecto.Changeset.t() | atom()}
  def create_message(%Event{} = event, params, file \\ nil) do
    with {:ok, data} <- read_file(file) do
      Repo.transaction(fn ->
        params
        |> Map.new(fn {key, value} -> {to_string(key), value} end)
        |> Map.merge(%{"project_id" => event.project_id, "event_id" => event.id})
        |> EventMessage.creation_changeset()
        |> Repo.insert()
        |> case do
          {:ok, message} ->
            put_file!(message, file, data)
            message

          {:error, changeset} ->
            Repo.rollback(changeset)
        end
      end)
    end
  end

  @doc """
  Updates a draft. A new `file` replaces the old one; `remove_file?` removes
  it. A message that was sent cannot be changed.
  """
  @spec update_message(EventMessage.t(), map(), map() | nil, boolean()) ::
          {:ok, EventMessage.t()} | {:error, Ecto.Changeset.t() | atom()}
  def update_message(%EventMessage{} = message, params, file \\ nil, remove_file? \\ false) do
    with {:ok, data} <- read_file(file) do
      Repo.transaction(fn ->
        message = lock_draft!(message)

        case message |> EventMessage.update_changeset(params) |> Repo.update() do
          {:ok, message} ->
            if remove_file? or file, do: delete_files!(message)
            put_file!(message, file, data)
            message

          {:error, changeset} ->
            Repo.rollback(changeset)
        end
      end)
    end
  end

  @doc "Deletes a draft."
  @spec delete_message(EventMessage.t()) :: :ok | {:error, atom()}
  def delete_message(%EventMessage{} = message) do
    Repo.transaction(fn -> message |> lock_draft!() |> Repo.delete!() end)
    |> case do
      {:ok, _message} -> :ok
      {:error, _} = error -> error
    end
  end

  defp lock_draft!(%EventMessage{id: id}) do
    from(m in EventMessage, where: m.id == ^id, lock: "FOR UPDATE")
    |> Repo.one()
    |> case do
      %EventMessage{state: :draft} = draft -> draft
      _ -> Repo.rollback(:message_sent)
    end
  end

  defp read_file(nil), do: {:ok, nil}

  defp read_file(%{path: path}) do
    with {:ok, data} <- File.read(path) do
      cond do
        not Attachment.pdf?(data) -> {:error, :not_a_pdf}
        byte_size(data) > Attachment.max_byte_size() -> {:error, :too_large}
        true -> {:ok, data}
      end
    end
  end

  defp put_file!(_message, nil, _data), do: :ok

  defp put_file!(message, %{filename: filename}, data) do
    %{
      project_id: message.project_id,
      event_message_id: message.id,
      filename: Attachment.clean_filename(filename),
      content_type: "application/pdf",
      byte_size: byte_size(data),
      data: data
    }
    |> Attachment.message_changeset()
    |> Repo.insert!()
  end

  defp delete_files!(message) do
    from(a in Attachment, where: a.event_message_id == ^message.id) |> Repo.delete_all()
  end

  @doc "The files of a message, without their content."
  @spec files(EventMessage.t()) :: [Attachment.t()]
  def files(%EventMessage{id: id}) do
    from(a in Attachment, where: a.event_message_id == ^id, order_by: [asc: a.id])
    |> Repo.all()
  end

  @doc "Returns a file of the message including its content, or `nil`."
  @spec get_file(EventMessage.t(), term()) :: Attachment.t() | nil
  def get_file(%EventMessage{id: id}, file_id) do
    from(a in Attachment,
      where: a.event_message_id == ^id and a.id == ^file_id,
      select: a,
      select_merge: %{data: a.data}
    )
    |> Repo.one()
  rescue
    Ecto.Query.CastError -> nil
  end

  @doc """
  Records the files of the message as attachments of a sent email (table
  `message_attachments`, ADR 0003).
  """
  @spec attach_files(Keila.Mailings.Message.t(), EventMessage.t()) :: :ok
  def attach_files(%Keila.Mailings.Message{id: message_id}, %EventMessage{} = message) do
    message
    |> files()
    |> Enum.with_index()
    |> Enum.each(fn {file, position} ->
      %{
        message_id: message_id,
        file_id: file.id,
        filename: file.filename,
        content_type: file.content_type,
        position: position
      }
      |> Keila.Mailings.MessageAttachment.creation_changeset()
      |> Repo.insert!()
    end)
  end

  # ---------------------------------------------------------------------------
  # Recipients and check
  # ---------------------------------------------------------------------------

  @doc """
  Participants in `group`: invited, still an active contact and not removed
  by the organisers.

  - `:accepted`: coming (in opt-out events also the planned ones)
  - `:open`: no reply yet
  - `:not_declined`: everyone who has not declined
  - `:declined`: everyone who declined
  """
  @spec recipients(Event.t(), atom()) :: [Participant.t()]
  def recipients(%Event{} = event, group) do
    invited =
      from(n in Notification,
        where: n.event_id == ^event.id and n.kind in [:invitation, :confirmation],
        select: n.participant_id
      )

    from(p in Participant,
      join: c in assoc(p, :contact),
      where: p.event_id == ^event.id,
      where: c.status == :active,
      where: p.state != :cancelled_by_organiser,
      where: p.id in subquery(invited),
      order_by: [asc: c.last_name, asc: c.first_name, asc: c.email],
      preload: [contact: c]
    )
    |> group_filter(event, group)
    |> Repo.all()
  end

  defp group_filter(query, event, :accepted),
    do: where(query, [p], p.state in ^Map.fetch!(@coming_states, event.reply_mode))

  defp group_filter(query, _event, :open),
    do: where(query, [p], is_nil(p.replied_at) and p.state != :declined)

  defp group_filter(query, _event, :not_declined), do: where(query, [p], p.state != :declined)
  defp group_filter(query, _event, :declined), do: where(query, [p], p.state == :declined)

  @doc "Number of recipients for each group."
  @spec group_counts(Event.t()) :: %{atom() => non_neg_integer()}
  def group_counts(%Event{} = event),
    do: Map.new(EventMessage.groups(), &{&1, length(recipients(event, &1))})

  @doc "True if the participant still belongs to the group of the message."
  @spec in_group?(Event.t(), Participant.t(), EventMessage.t()) :: boolean()
  def in_group?(%Event{} = event, %Participant{} = participant, %EventMessage{group: group}) do
    case group do
      :accepted -> participant.state in Map.fetch!(@coming_states, event.reply_mode)
      :open -> is_nil(participant.replied_at) and participant.state != :declined
      :not_declined -> participant.state != :declined
      :declined -> participant.state == :declined
    end
  end

  @doc """
  The check before sending: number of recipients, a few names, the sender
  and the checks (recipients, sender, a mentioned but missing file).
  """
  @spec check(Event.t(), EventMessage.t()) :: SendCheck.t()
  def check(%Event{} = event, %EventMessage{} = message) do
    recipients = recipients(event, message.group)
    sender = sender(event)

    mentions? = SendCheck.mentions_attachment?([message.subject, message.body])

    %SendCheck{
      kind: :message,
      count: length(recipients),
      samples: recipients |> Enum.take(@sample_size) |> Enum.map(&display_name(&1.contact)),
      sources: [],
      sender: sender,
      language: event.language,
      previous: nil,
      checks: [
        %Check{key: :recipients, result: if(recipients == [], do: :error, else: :ok)},
        %Check{key: :sender, result: if(sender, do: :ok, else: :error)},
        %Check{key: :published, result: if(event.state == :published, do: :ok, else: :error)},
        %Check{
          key: :attachments,
          result: if(mentions? and files(message) == [], do: :warning, else: :ok)
        }
      ]
    }
  end

  defp sender(%Event{sender_id: nil}), do: nil

  defp sender(%Event{project_id: project_id, sender_id: sender_id}) do
    case Keila.Mailings.get_project_sender(project_id, sender_id) do
      nil -> nil
      sender -> sender.from_email
    end
  end

  defp display_name(contact) do
    [contact.first_name, contact.last_name]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" ")
    |> case do
      "" -> contact.email
      name -> name
    end
  end

  # ---------------------------------------------------------------------------
  # Sending
  # ---------------------------------------------------------------------------

  @doc """
  Sends a draft to its group, after the check allows it (warnings must be
  confirmed). Returns the number of emails.
  """
  @spec send_message(Event.t(), EventMessage.t(), Events.actor(), boolean()) ::
          {:ok, non_neg_integer()} | {:error, atom()}
  def send_message(%Event{} = event, %EventMessage{} = message, actor, warnings_confirmed?) do
    Repo.transaction(fn ->
      message = lock_draft!(message)
      check = check(event, message)

      if not SendCheck.allowed?(check, warnings_confirmed?), do: Repo.rollback(:check_failed)
      count = do_send(event, message, actor)
      Events.enqueue_pending_notifications(event)
      count
    end)
  end

  defp do_send(event, message, actor) do
    count =
      event
      |> recipients(message.group)
      |> Enum.count(fn participant ->
        %{
          project_id: event.project_id,
          event_id: event.id,
          participant_id: participant.id,
          kind: :message,
          event_version: event.version,
          event_message_id: message.id,
          dedupe_key: "message:#{message.id}:#{participant.id}"
        }
        |> Notification.creation_changeset()
        |> Repo.insert(on_conflict: :nothing, conflict_target: :dedupe_key)
        |> case do
          {:ok, %Notification{id: id}} when not is_nil(id) -> true
          _ -> false
        end
      end)

    message
    |> Ecto.Changeset.change(
      state: :sent,
      sent_at: DateTime.utc_now() |> DateTime.truncate(:second),
      sent_count: count
    )
    |> Repo.update!()

    Events.audit(event, nil, actor, "message_sent", message.group, to_string(count))
    count
  end
end
