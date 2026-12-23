defmodule Keila.Polls.OpenNotification do
  @moduledoc """
  Which email belongs to which answer of an open date poll. Each kind exists
  once per answer:

    * `:link` - the personal link, sent after the answer
    * `:date` - the chosen date

  `message_id` is empty until the email is written, and again once its message
  was deleted after sending. See `Keila.Polls.OpenMailer`.
  """
  use Keila.Schema, prefix: "pon"

  schema "poll_open_notifications" do
    belongs_to(:response, Keila.Polls.OpenResponse, type: Keila.Polls.OpenResponse.Id)
    belongs_to(:message, Keila.Mailings.Message, type: Keila.Mailings.Message.Id)

    field(:kind, Ecto.Enum, values: [link: 0, date: 1])

    timestamps()
  end
end
