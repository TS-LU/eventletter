defmodule Keila.Bounces do
  @moduledoc """
  Returned emails (bounces) read from a mailbox through IMAP (Eventletter).

  Off unless `BOUNCE_IMAP_HOST` is set. The mailbox is only read: nothing in it
  is moved, deleted or marked as read. Of emails that are not delivery status
  reports only the `Content-Type` header is fetched.

  A report counts if the returned email carries the message id header of
  `Keila.Delivery` and the report names the recipient of that message as
  failed. The message is then marked as bounced. The contact is not changed.

  Messages of senders whose service reports bounces itself are left alone: the
  webhook does more than a mark, and only for a message not yet marked.
  """
  use Keila.Repo
  require Logger

  alias Keila.Bounces.{IMAP, Mailbox, Report}
  alias Keila.Mailings.{Campaign, Message, Sender}

  # Emails handled per run; the rest follows with the next run.
  @batch 200
  # Larger emails are not downloaded.
  @max_size 10_000_000
  # A message id is short. Longer values are not decoded (that takes quadratic
  # time) and larger numbers do not fit into the database.
  @max_id_length 40
  @max_id 9_223_372_036_854_775_807
  # Senders whose service reports bounces by webhook.
  @webhook_sender_types ["ses", "shared_ses"]

  @doc "Whether a mailbox is configured."
  @spec enabled?() :: boolean()
  def enabled?, do: config()[:host] not in [nil, ""]

  @doc """
  Reads the new emails of the mailbox. Returns the number of messages that
  were newly marked as bounced.
  """
  @spec check() :: {:ok, non_neg_integer()} | {:error, term()}
  def check do
    config = config()

    with true <- enabled?() || {:ok, 0},
         {:ok, conn} <- IMAP.connect(config) do
      try do
        read(conn, config)
      after
        IMAP.close(conn)
      end
    end
  end

  defp read(conn, config) do
    with {:ok, uid_validity} <- IMAP.examine(conn, config[:folder] || "INBOX"),
         mailbox = load_mailbox(config, uid_validity),
         {:ok, uids} <- IMAP.uids_after(conn, mailbox.last_uid) do
      uids
      |> Enum.take(@batch)
      |> Enum.reduce_while({:ok, 0}, fn uid, {:ok, count} ->
        case fetch_report(conn, uid) do
          {:ok, raw} ->
            count = count + process_safely(uid, raw)
            remember(mailbox, uid)
            {:cont, {:ok, count}}

          {:error, reason} ->
            {:halt, {:error, reason}}
        end
      end)
    end
  end

  # One email must not hold up all that follow. Without a database the run stops
  # and the email is read again.
  defp process_safely(uid, raw) do
    process(raw)
  rescue
    error in [DBConnection.ConnectionError] ->
      reraise error, __STACKTRACE__

    error ->
      Logger.warning("Bounce mailbox: skipped email #{uid} (#{inspect(error.__struct__)})")
      0
  end

  # The email if it is a delivery status report, otherwise an empty binary.
  defp fetch_report(conn, uid) do
    result =
      with {:ok, size, content_type} <- IMAP.fetch_content_type(conn, uid) do
        cond do
          not Report.report_type?(content_type) ->
            {:ok, ""}

          size > @max_size ->
            Logger.warning("Bounce mailbox: skipped a report of #{size} bytes")
            {:ok, ""}

          true ->
            IMAP.fetch(conn, uid)
        end
      end

    # The server refuses this one email: go on with the next.
    case result do
      {:error, :refused} ->
        Logger.warning("Bounce mailbox: the server did not hand out email #{uid}")
        {:ok, ""}

      other ->
        other
    end
  end

  @doc """
  Applies one email. Returns 1 if a message was newly marked as bounced, else 0.
  """
  @spec process(binary()) :: 0 | 1
  def process(raw) do
    case Report.parse(raw) do
      {:ok, report} -> apply_report(report)
      :ignore -> 0
    end
  end

  defp apply_report(%{message_id: header, failures: failures}) do
    with true <- byte_size(header) <= @max_id_length,
         {:ok, id} when id <= @max_id <- Message.Id.dump(header),
         %{recipient_email: email} = message when is_binary(email) <- Repo.get(Message, header),
         {_address, kind} <- Enum.find(failures, &same_address?(&1, email)),
         false <- reported_by_webhook?(message) do
      mark(message, kind)
    else
      _ -> 0
    end
  end

  defp reported_by_webhook?(message) do
    sender_id =
      message.sender_id ||
        (message.campaign_id && Repo.get!(Campaign, message.campaign_id).sender_id)

    case sender_id && Repo.get(Sender, sender_id) do
      %{config: %{type: type}} -> type in @webhook_sender_types
      _ -> false
    end
  end

  defp same_address?({address, _kind}, email),
    do: String.downcase(address) == String.downcase(email)

  defp mark(message, kind) do
    {field, event} =
      case kind do
        :hard -> {:hard_bounce_received_at, "hard_bounce"}
        :soft -> {:soft_bounce_received_at, "soft_bounce"}
      end

    {:ok, count} =
      Repo.transaction(fn ->
        from(m in Message, where: m.id == ^message.id and is_nil(field(m, ^field)))
        |> Repo.update_all(set: [{field, DateTime.utc_now(:second)}])
        |> case do
          {1, _} ->
            if message.contact_id do
              Keila.Tracking.log_event(event, message.contact_id, message.id, %{
                "source" => "imap"
              })
            end

            1

          {0, _} ->
            0
        end
      end)

    count
  end

  # Where reading stopped. A new UIDVALIDITY means that the server numbered the
  # emails anew; marking is repeatable, so reading starts over.
  defp load_mailbox(config, uid_validity) do
    key =
      :crypto.hash(:sha256, "#{config[:user]}\n#{config[:host]}\n#{config[:folder]}")
      |> Base.encode16(case: :lower)

    case Repo.get(Mailbox, key) do
      %Mailbox{uid_validity: ^uid_validity} = mailbox -> mailbox
      _ -> %Mailbox{key: key, uid_validity: uid_validity, last_uid: 0}
    end
  end

  defp remember(mailbox, uid) do
    Repo.insert!(%{mailbox | last_uid: uid, __meta__: %Mailbox{}.__meta__},
      on_conflict: {:replace, [:uid_validity, :last_uid, :updated_at]},
      conflict_target: :key
    )
  end

  defp config, do: Application.get_env(:keila, __MODULE__, [])
end
