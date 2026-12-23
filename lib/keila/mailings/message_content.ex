defmodule Keila.Mailings.MessageContent do
  @moduledoc """
  Takes the person and the content out of emails that were sent. The rows stay
  for the numbers, the unsubscribe link and bounces; they no longer tell who got
  which email. An email that is still waiting is not sent any more.
  """
  use Keila.Repo

  alias Keila.Mailings.{Message, MessageAttachment}

  @doc "Erases the emails of the query. Call it in a transaction."
  @spec erase(Ecto.Query.t()) :: :ok
  def erase(messages) do
    from(m in messages, where: m.status in [:ready, :queued, :unrendered])
    |> Repo.update_all(
      set: [status: :failed, retry_at: nil, failed_at: DateTime.utc_now(:second)]
    )

    message_ids = from(m in messages, select: m.id)
    Repo.delete_all(from(a in MessageAttachment, where: a.message_id in subquery(message_ids)))

    Repo.update_all(messages,
      set: [
        recipient_email: nil,
        recipient_name: nil,
        subject: nil,
        html_body: nil,
        text_body: nil,
        cc: [],
        bcc: [],
        headers: %{}
      ]
    )

    :ok
  end

  @doc "The emails with these ids, for `erase/1`; `ids` is a query."
  @spec with_ids(Ecto.Query.t()) :: Ecto.Query.t()
  def with_ids(ids), do: from(m in Message, where: m.id in subquery(ids))
end
