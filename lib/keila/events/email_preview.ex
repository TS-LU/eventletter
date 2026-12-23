defmodule Keila.Events.EmailPreview do
  @moduledoc """
  Preview and test email of event emails (ADR 0009, step 1).

  Both use the same parameters as the real email (`Keila.Events.EmailMessage`)
  for a sample participant: the name of the first invited contact, or an
  invented name when nobody is invited yet. The sample never carries a real
  participant id, so the reply link in a preview or test email does not work
  and cannot change anybody's reply. Neither function changes participants
  or creates outbox rows.
  """

  use Keila.Repo

  alias Keila.Contacts.Contact
  alias Keila.Events
  alias Keila.Events.{CalendarFile, EmailMessage, Event, Participant}
  alias Keila.Mailings.TransactionalMessage

  @kinds [:invitation, :update, :reminder]
  @sample_id "preview"

  @doc "Email kinds that can be previewed."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc "Parses a kind from a request parameter, defaulting to `:invitation`."
  @spec parse_kind(String.t() | nil) :: atom()
  def parse_kind(value) do
    Enum.find(@kinds, :invitation, &(to_string(&1) == value))
  end

  @doc """
  Renders the email of `kind` (or `{:message, message}`) for the sample participant.
  Returns subject, HTML and the name of the sample recipient.
  """
  @spec render(Event.t(), atom()) ::
          {:ok, %{subject: String.t(), html_body: String.t(), recipient: String.t()}}
          | {:error, term()}
  def render(%Event{} = event, kind)
      when kind in @kinds or (is_tuple(kind) and elem(kind, 0) == :message) do
    with :ok <- check_sender(event) do
      participant = sample_participant(event)
      {params, _content} = message_params(event, kind, participant)

      params =
        Map.merge(params, %{
          "recipient_email" => participant.contact.email,
          "recipient_name" => recipient_name(participant.contact)
        })

      case TransactionalMessage.preview(event.project_id, params) do
        {:ok, %{valid?: true} = output} ->
          {:ok,
           %{
             subject: output.subject,
             html_body:
               String.replace(output.html_body, EmailMessage.unsubscribe_placeholder(), "#"),
             recipient: recipient_name(participant.contact)
           }}

        {:ok, output} ->
          {:error, {:rendering_failed, output.errors}}

        error ->
          error
      end
    end
  end

  @doc """
  Subject and texts of the email of `kind` as written for `contact`, for the
  archive (ADR 0026). No participant is looked up, and nothing is sent. The
  HTML has the layout of the event when a sender is chosen.
  """
  @spec content(Event.t(), atom() | tuple(), Contact.t()) :: map()
  def content(%Event{} = event, kind, %Contact{} = contact) do
    participant = %Participant{sample_participant_of(event) | contact: contact}
    {params, content} = message_params(event, kind, participant)

    params =
      Map.merge(params, %{
        "recipient_email" => contact.email,
        "recipient_name" => recipient_name(contact)
      })

    html =
      with :ok <- check_sender(event),
           {:ok, %{valid?: true} = output} <-
             TransactionalMessage.preview(event.project_id, params) do
        String.replace(output.html_body, EmailMessage.unsubscribe_placeholder(), "#")
      else
        _ -> content.html_body
      end

    %{subject: content.subject, text_body: content.text_body, html_body: html}
  end

  @doc """
  Sends the email of `kind` for the sample participant to `email` only,
  through the event's sender, with "[Test]" in front of the subject.
  """
  @spec send_test(Event.t(), atom(), String.t()) :: :ok | {:error, term()}
  def send_test(%Event{} = event, kind, email)
      when (kind in @kinds or (is_tuple(kind) and elem(kind, 0) == :message)) and is_binary(email) do
    with :ok <- check_sender(event) do
      participant = sample_participant(event)
      {params, content} = message_params(event, kind, participant)

      params =
        params
        |> Map.put("recipient_email", email)
        |> update_in(["assigns", "subject"], &Keila.Events.Emails.short_label("[Test] " <> &1))

      result =
        Repo.transact(fn ->
          with {:ok, message} <- TransactionalMessage.deliver(event.project_id, params) do
            message
            |> Ecto.Changeset.change(
              text_body: content.text_body,
              html_body:
                String.replace(message.html_body, EmailMessage.unsubscribe_placeholder(), "#")
            )
            |> Repo.update!()

            case kind do
              {:message, event_message} ->
                Keila.Events.EventMessages.attach_files(message, event_message)

              _kind ->
                Events.attach_event_files(message, event)
            end

            CalendarFile.attach(message, kind, event, participant)

            {:ok, :ok}
          end
        end)

      case result do
        {:ok, :ok} -> :ok
        error -> error
      end
    end
  end

  @doc """
  Sample participant: the first invited contact, or an invented contact.
  The participant id is a fixed placeholder, never a real one.
  """
  @spec sample_participant(Event.t()) :: Participant.t()
  def sample_participant(%Event{} = event) do
    contact =
      Repo.one(
        from(p in Participant,
          join: c in assoc(p, :contact),
          where: p.event_id == ^event.id,
          order_by: [asc: c.last_name, asc: c.first_name, asc: c.email],
          limit: 1,
          select: c
        )
      ) ||
        %Contact{first_name: "Alex", last_name: "Example", email: "alex@example.org"}

    %Participant{sample_participant_of(event) | contact: contact}
  end

  defp sample_participant_of(event) do
    %Participant{
      id: @sample_id,
      event_id: event.id,
      project_id: event.project_id,
      state: if(event.reply_mode == :opt_out, do: :planned, else: :pending),
      link_version: 0
    }
  end

  defp message_params(event, kind, participant) do
    attachments =
      case kind do
        {:message, event_message} -> Keila.Events.EventMessages.files(event_message)
        _kind -> Events.get_event_attachments(event)
      end

    {params, content} = EmailMessage.params(kind, event, participant, attachments)
    {Map.delete(params, "contact_id"), content}
  end

  defp check_sender(%Event{sender_id: nil}), do: {:error, :no_sender}
  defp check_sender(_event), do: :ok

  defp recipient_name(%Contact{} = contact) do
    [contact.first_name, contact.last_name]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" ")
    |> case do
      "" -> contact.email
      name -> name
    end
  end
end
