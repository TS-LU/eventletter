defmodule Keila.Delivery do
  @moduledoc """
  Delivery status of the emails to the participants of events and date polls.

  Every email gets the header `X-Eventletter-Message` with the id of its
  message, so that a returned email can be matched to it later.

  The status of a participant comes from their latest email that was not
  skipped:

    * `:failed` - the mail server refused it, a bounce was recorded, or an
      organiser marked the person by hand (`delivery_failed_at`)
    * `:sent` - the mail server accepted it. This does not mean that it
      arrived or was read.
    * `:pending` - waiting in the outbox
    * `nil` - no email so far
  """
  import Ecto.Query

  alias Keila.Repo
  alias Keila.Mailings.Message

  @header "X-Eventletter-Message"

  @type status :: :sent | :pending | :failed | nil

  @doc "Name of the header that carries the message id."
  def header, do: @header

  @doc "Adds the message id header to an email."
  @spec put_header(Swoosh.Email.t(), %{id: term()}) :: Swoosh.Email.t()
  def put_header(email, %{id: id}) when not is_nil(id),
    do: Swoosh.Email.header(email, @header, to_string(id))

  def put_header(email, _message), do: email

  @doc "Checks whether the message belongs to an event or poll notification."
  @spec participant_message?(Message.id()) :: boolean()
  def participant_message?(message_id) do
    Repo.exists?(from(n in Keila.Events.Notification, where: n.message_id == ^message_id)) or
      Repo.exists?(from(n in Keila.Polls.Notification, where: n.message_id == ^message_id))
  end

  @doc """
  Returns the status per participant id for the given notification schema
  (`Keila.Events.Notification` or `Keila.Polls.Notification`) and the field
  and value that select the notifications, such as `:event_id`.
  """
  @spec statuses(module(), atom(), term(), [map()]) :: %{term() => status()}
  def statuses(notification_schema, field, value, participants) do
    latest =
      from(n in notification_schema,
        left_join: m in Message,
        on: m.id == n.message_id,
        where: field(n, ^field) == ^value and n.state != :skipped,
        distinct: n.participant_id,
        order_by: [desc: n.inserted_at, desc: n.id],
        select:
          {n.participant_id, n.state, m.status,
           coalesce(m.hard_bounce_received_at, m.soft_bounce_received_at)}
      )
      |> Repo.all()
      |> Map.new(fn {participant_id, state, message_status, bounce} ->
        {participant_id, status(state, message_status, bounce)}
      end)

    Map.new(participants, fn participant ->
      status =
        if participant.delivery_failed_at,
          do: :failed,
          else: Map.get(latest, participant.id)

      {participant.id, status}
    end)
  end

  defp status(_state, _message_status, bounce) when not is_nil(bounce), do: :failed
  defp status(:failed, _message_status, _bounce), do: :failed
  defp status(_state, :failed, _bounce), do: :failed
  defp status(_state, :sent, _bounce), do: :sent
  defp status(_state, _message_status, _bounce), do: :pending
end
