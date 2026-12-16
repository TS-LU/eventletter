defmodule Keila.Mailings.DeliveryRetry do
  @moduledoc """
  Emails that the mail server refuses for the moment (Eventletter).

  A reply that starts with 4, for example 421 or 451 with greylisting, asks to
  try again later. The message goes back to the messages that are ready, with a
  time before which the scheduler leaves it, so that the rate limits of the
  sender apply again. After the last pause, about a day in total, it counts as
  failed. Other errors are not retried: a 5xx reply is final, and after a lost
  connection the server may already have the email.
  """

  use Keila.Repo
  alias Keila.Mailings.Message

  # Pauses in minutes
  @pauses [5, 15, 30, 60, 120, 240, 480, 480]

  @doc "The pauses between the tries, in minutes."
  @spec pauses() :: [pos_integer()]
  def pauses, do: @pauses

  @doc "True for an error that Swoosh returns for a 4xx reply of an SMTP server."
  @spec temporary?(term()) :: boolean()
  def temporary?({type, {:temporary_failure, _host, "4" <> _}})
      when type in [:send, :retries_exceeded, :no_more_hosts],
      do: true

  def temporary?(_reason), do: false

  @doc """
  Puts a queued message back for another try. Returns `:failed` when it had
  its last try.
  """
  @spec retry_later(Message.t()) :: :ok | :failed
  def retry_later(%Message{id: id, send_attempts: attempts}) do
    case Enum.at(@pauses, attempts) do
      nil ->
        :failed

      minutes ->
        retry_at =
          DateTime.utc_now() |> DateTime.add(minutes, :minute) |> DateTime.truncate(:second)

        from(m in Message,
          where: m.id == ^id and m.status == :queued,
          update: [
            set: [
              status: :ready,
              retry_at: ^retry_at,
              send_attempts: ^(attempts + 1),
              updated_at: fragment("NOW()")
            ]
          ]
        )
        |> Repo.update_all([])

        :ok
    end
  end

  @doc "The messages of a campaign that wait for another try."
  @spec waiting_count(Keila.Mailings.Campaign.id()) :: non_neg_integer()
  def waiting_count(campaign_id) do
    from(m in Message,
      where: m.campaign_id == ^campaign_id and m.status == :ready and not is_nil(m.retry_at)
    )
    |> Repo.aggregate(:count)
  end
end
