defmodule Keila.Events.CalendarFile do
  @moduledoc """
  The calendar file (`event.ics`, see `Keila.Events.Ics`) that goes with the
  emails of an event.

  It is made for each message when the message is created and kept with it in
  `message_attachments`. The UID stays the same, so the file of an update
  moves the entry in the calendar and the file of a cancellation marks it as
  cancelled.
  """
  use Keila.Repo

  alias Keila.Events.{Attachment, Event, Ics, Participant}
  alias Keila.Mailings.{Message, MessageAttachment}

  @filename "event.ics"
  @kinds [:invitation, :update, :reminder, :promoted, :confirmation, :cancellation]

  @doc "File name of the calendar file."
  @spec filename() :: String.t()
  def filename, do: @filename

  @doc """
  Whether the email of `kind` to `participant` carries the calendar file.
  Messages written by organisers do not, and neither do emails to people on
  the waiting list. A cancellation always does, because an entry can come from
  an earlier email.
  """
  @spec attached?(atom() | {:message, struct()}, Participant.t()) :: boolean()
  def attached?(:cancellation, _participant), do: true
  def attached?(_kind, %Participant{state: :waitlisted}), do: false
  def attached?(kind, _participant), do: kind in @kinds

  @doc "Adds the calendar file to a message, after the PDF files of the event."
  @spec attach(Message.t(), atom() | {:message, struct()}, Event.t(), Participant.t()) :: :ok
  def attach(%Message{id: message_id}, kind, %Event{} = event, %Participant{} = participant) do
    if attached?(kind, participant) do
      %{
        message_id: message_id,
        data: Ics.build_for(event, participant),
        filename: @filename,
        content_type: "text/calendar",
        position: Attachment.max_files()
      }
      |> MessageAttachment.data_changeset()
      |> Repo.insert!()
    end

    :ok
  end
end
