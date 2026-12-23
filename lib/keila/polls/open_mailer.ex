defmodule Keila.Polls.OpenMailer do
  @moduledoc """
  Emails to people who answered an open date poll and left an address:

    * `:link` - right after the answer, for either purpose. It says why the
      address got it and holds a link of its own (`Keila.Polls.Open.email_url/1`).
      Only who opens that link can confirm the address.
    * `:date` - the chosen date, only to confirmed addresses that asked for it.

  The message is linked to no contact, also when one has the same address.

  ## Address and message are deleted

    * without a confirmation 48 hours after the answer
    * with the confirmation, if the address was only for the link
    * once the email with the date was sent, or an email failed for good
    * 14 days after the end of the poll at the latest, and never later than
      the answer (`Keila.Polls.Open.address_until/2`)

  Messages that were sent go with the next run of
  `Keila.Polls.OpenPurgeWorker`, also from the send log. An email for which the
  address was deleted is no longer sent.

  ## Limits

  Per address three emails in a day, in the whole instance; spellings such as
  `name+tag@` count as the same address. Beyond that the
  email with the link is dropped, and the one with the date waits. Per hour 100
  per poll, 300 per project and 1,000 in the instance; both kinds wait for
  these. The open registration counts its emails separately. The page never
  tells whether an email was sent.
  """
  use Keila.Repo
  require Logger

  alias Keila.Events.EmailMessage
  alias Keila.Mailings.{Message, MessageAttachment, TransactionalMessage}

  alias Keila.Polls.{
    Ics,
    Open,
    OpenEmails,
    OpenMailWorker,
    OpenNotification,
    OpenResponse,
    OpenSend,
    Poll
  }

  @address_limit 3
  # A little less than a day: the job that deletes runs once an hour, and no
  # counter gets older than 24 hours.
  @address_window 23 * 3600
  @poll_limit 100
  @project_limit 300
  @instance_limit 1_000
  # Seconds until an email that has to wait is tried again
  @wait 30 * 60
  @batch 200

  # ---------------------------------------------------------------------------
  # Queue
  # ---------------------------------------------------------------------------

  @doc "Queues the email with the personal link of a new answer, in its transaction."
  @spec queue_link(OpenResponse.t()) :: :ok
  def queue_link(%OpenResponse{} = response) do
    queue([response.id], :link)
    :ok
  end

  @doc "How many people are told the date when it is fixed now."
  @spec date_recipient_count(Poll.t(), DateTime.t()) :: non_neg_integer()
  def date_recipient_count(%Poll{} = poll, now \\ DateTime.utc_now()),
    do: poll |> date_recipients(now) |> length()

  @doc """
  Called when the chosen date of a poll was saved, in the same transaction and
  with the poll locked. Queues the email for everybody who is waiting for the
  date and returns their number. An email that is written but not yet on its
  way is replaced, so that it does not name an earlier choice. Who has got the
  email gets no second one: the address is deleted.
  """
  @spec date_chosen(Poll.t(), DateTime.t()) :: non_neg_integer()
  def date_chosen(%Poll{} = poll, now \\ DateTime.utc_now()) do
    from(m in Message,
      join: n in OpenNotification,
      on: n.message_id == m.id,
      join: r in OpenResponse,
      on: r.id == n.response_id,
      where: r.poll_id == ^poll.id and n.kind == :date and m.status == :ready
    )
    |> Repo.delete_all()

    if poll.chosen_option_id && poll.sender_id,
      do: poll |> date_recipients(now) |> queue(:date),
      else: 0
  end

  @doc "Queues the email with the date for one answer that was confirmed later."
  @spec queue_date(OpenResponse.t()) :: :ok
  def queue_date(%OpenResponse{} = response) do
    queue([response.id], :date)
    :ok
  end

  defp date_recipients(poll, now) do
    with %{} = settings <- Open.settings(poll),
         true <- before_deadline?(poll, settings, now) do
      from(r in OpenResponse,
        left_join: n in OpenNotification,
        on: n.response_id == r.id and n.kind == :date,
        where: r.poll_id == ^poll.id and r.wants_date,
        where: not is_nil(r.email) and not is_nil(r.email_confirmed_at),
        where: is_nil(n.message_id),
        select: r.id
      )
      |> Repo.all()
    else
      _ -> []
    end
  end

  # Fixing the date closes the poll, so the time counts from now at the latest.
  defp before_deadline?(poll, settings, now) do
    if Open.ended?(poll, now),
      do: DateTime.before?(now, Open.address_until(poll, settings)),
      else: settings.retention_days > 0
  end

  defp queue(response_ids, kind) do
    now = DateTime.utc_now(:second)

    rows =
      for id <- response_ids,
          do: %{response_id: id, kind: kind, inserted_at: now, updated_at: now}

    Repo.insert_all(OpenNotification, rows, on_conflict: :nothing)

    from(n in OpenNotification,
      where: n.response_id in ^response_ids and n.kind == ^kind and is_nil(n.message_id),
      select: n.id
    )
    |> Repo.all()
    |> Enum.map(&OpenMailWorker.new(%{"notification_id" => &1}))
    |> Oban.insert_all()
    |> length()
  end

  # ---------------------------------------------------------------------------
  # Write
  # ---------------------------------------------------------------------------

  @doc """
  Writes the email of a notification, if it still applies and is within the
  limits. The poll and the answer are locked, so that neither the date nor the
  address changes meanwhile.
  """
  @spec deliver(OpenNotification.id(), DateTime.t()) ::
          :ok | {:snooze, pos_integer()} | {:error, atom()}
  def deliver(id, now \\ DateTime.utc_now()) do
    Repo.transaction(fn ->
      with %OpenNotification{} = notification <- Repo.get(OpenNotification, id),
           {%Poll{} = poll, %OpenResponse{} = response} <- lock(notification),
           # Read again: another job may have written it before the lock
           %OpenNotification{message_id: nil} = notification <- Repo.get(OpenNotification, id),
           true <- applies?(notification.kind, response, poll, now) do
        write(notification, poll, response, now)
      else
        _ -> :ok
      end
    end)
    |> case do
      {:ok, result} -> result
      {:error, reason} when reason in [:insufficient_credits, :account_not_active] -> wait()
      {:error, reason} -> {:error, reason}
    end
  end

  defp wait, do: {:snooze, @wait}

  # The same order as in `Keila.Polls.Open`
  defp lock(%OpenNotification{response_id: response_id}) do
    poll_id = from(r in OpenResponse, where: r.id == ^response_id, select: r.poll_id)

    poll = Repo.one(from(p in Poll, where: p.id in subquery(poll_id), lock: "FOR SHARE"))

    response =
      Repo.one(from(r in OpenResponse, where: r.id == ^response_id, lock: "FOR UPDATE"))

    {poll && Repo.preload(poll, :options), response}
  end

  defp applies?(kind, response, poll, now) do
    settings = Open.settings(poll)

    not is_nil(poll.sender_id) and Open.address_kept?(response, poll, settings, now) and
      case kind do
        :link -> is_nil(response.email_confirmed_at)
        :date -> response.wants_date and confirmed?(response) and chosen?(poll)
      end
  end

  defp confirmed?(response), do: not is_nil(response.email_confirmed_at)
  defp chosen?(poll), do: not is_nil(poll.chosen_option_id)

  defp write(notification, poll, response, now) do
    case {count_send(poll, response.email, now), notification.kind} do
      {:ok, kind} ->
        message = insert_message!(kind, poll, response)
        notification |> change(message_id: message.id) |> Repo.update!()
        :ok

      {{:limit, :address}, :link} ->
        limit_reached(poll, "for one address")
        forget([response.id])
        :ok

      {{:limit, which}, _kind} ->
        limit_reached(poll, if(which == :address, do: "for one address", else: "per hour"))
        wait()
    end
  end

  # Somebody may be filling the form by program; the operator should see it.
  defp limit_reached(poll, which),
    do: Logger.warning("Email of the open poll #{poll.id} not sent now: limit #{which} reached")

  # Checked and counted under one lock until the message is stored, so that
  # parallel jobs cannot pass a limit. If the message fails, nothing is counted.
  defp count_send(poll, email, now) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtext('poll_open_sends'))")

    now = DateTime.truncate(now, :second)
    hash = email_hash(email)
    of_address = where(sent_since(now, @address_window), [s], s.email_hash == ^hash)
    hour = sent_since(now, 3600)

    cond do
      reached?(of_address, @address_limit) ->
        {:limit, :address}

      reached?(where(hour, [s], s.poll_id == ^poll.id), @poll_limit) or
        reached?(where(hour, [s], s.project_id == ^poll.project_id), @project_limit) or
          reached?(hour, @instance_limit) ->
        {:limit, :hour}

      true ->
        Repo.insert!(%OpenSend{
          project_id: poll.project_id,
          poll_id: poll.id,
          email_hash: hash,
          inserted_at: now
        })

        :ok
    end
  end

  defp sent_since(now, seconds),
    do: from(s in OpenSend, where: s.inserted_at > ^DateTime.add(now, -seconds, :second))

  defp reached?(query, limit), do: Repo.aggregate(query, :count) >= limit

  # Keyed, so that the table does not tell which addresses got an email.
  defp email_hash(email) do
    key = KeilaWeb.Endpoint.config(:secret_key_base)
    :crypto.mac(:hmac, :sha256, key, "open-poll-send:" <> mailbox(email))
  end

  # Only for the counter: other spellings that usually reach the same mailbox
  # count as one address. The email itself goes to the address as entered.
  defp mailbox(email) do
    [local, domain] = String.split(email, "@", parts: 2)
    domain = ascii_domain(domain)

    local =
      case String.split(local, "+", parts: 2) do
        ["" | _] -> local
        [name | _] -> name
      end

    if domain in ["gmail.com", "googlemail.com"],
      do: String.replace(local, ".", "") <> "@gmail.com",
      else: local <> "@" <> domain
  end

  defp ascii_domain(domain) do
    domain
    |> String.to_charlist()
    |> :idna.encode([:uts46])
    |> to_string()
    |> String.downcase()
  catch
    # Not a domain that can be reached
    _kind, _reason -> domain
  end

  defp insert_message!(kind, poll, response) do
    content = OpenEmails.build(kind, poll, response, Open.unconfirmed_address_hours())

    params =
      poll
      |> EmailMessage.content_params(nil, nil, content)
      |> Map.delete("contact_id")
      |> Map.put("recipient_email", response.email)

    case TransactionalMessage.deliver(poll.project_id, params, private: true) do
      {:ok, message} ->
        # The formatted text part, as for the other emails of polls
        message = message |> change(text_body: content.text_body) |> Repo.update!(log: false)
        if kind == :date, do: attach_calendar(message, poll)
        message

      {:error, reason} ->
        # An invalid message holds the address, so only the kind is passed on
        Repo.rollback(if(is_atom(reason), do: reason, else: :invalid_message))
    end
  end

  defp attach_calendar(message, poll) do
    %{
      message_id: message.id,
      data: Ics.build(%{poll | online_meeting_url: nil}),
      filename: Ics.filename(),
      content_type: "text/calendar"
    }
    |> MessageAttachment.data_changeset()
    |> Repo.insert!(log: false)
  end

  # ---------------------------------------------------------------------------
  # Delete
  # ---------------------------------------------------------------------------

  @doc """
  Deletes the addresses of these answers with the emails to them, sent or not.
  The answers stay.
  """
  @spec forget([OpenResponse.id()]) :: :ok
  def forget(response_ids) do
    delete_messages(response_ids)

    from(r in OpenResponse, where: r.id in ^response_ids)
    |> Repo.update_all(set: [email: nil, wants_link: false, wants_date: false])

    :ok
  end

  @doc "Deletes the emails to the people who gave these answers, also from the send log."
  @spec delete_messages([OpenResponse.id()]) :: :ok
  def delete_messages(response_ids) do
    ids =
      from(n in OpenNotification,
        where: n.response_id in ^response_ids and not is_nil(n.message_id),
        select: n.message_id
      )

    from(m in Message, where: m.id in subquery(ids)) |> Repo.delete_all()
    :ok
  end

  @doc """
  Deletes the addresses whose time is over or that are no longer needed, the
  emails that were sent, and old counters. A step that fails is logged and does
  not hold up the others.
  """
  @spec clean_up(DateTime.t()) :: :ok
  def clean_up(now \\ DateTime.utc_now()) do
    step("Addresses past their time", fn -> now |> Open.due_addresses() |> forget_all() end)
    step("Addresses no longer needed", fn -> forget_all(finished()) end)

    # Those with the date went with the address, one step before
    step("Emails that were sent", fn ->
      ids =
        from(n in OpenNotification,
          where: n.kind == :link and not is_nil(n.message_id),
          select: n.message_id
        )

      from(m in Message, where: m.status == :sent and m.id in subquery(ids)) |> Repo.delete_all()
    end)

    step("Counters", fn ->
      until = DateTime.add(now, -@address_window, :second)
      Repo.delete_all(from(s in OpenSend, where: s.inserted_at <= ^until))
    end)

    :ok
  end

  # The date was sent, or an email failed for good: a link that did not arrive
  # is never confirmed.
  defp finished do
    from(r in OpenResponse,
      as: :response,
      where: not is_nil(r.email),
      where:
        exists(
          from(n in OpenNotification,
            join: m in Message,
            on: m.id == n.message_id,
            where: n.response_id == parent_as(:response).id,
            where: m.status == :failed or (n.kind == :date and m.status == :sent)
          )
        )
    )
  end

  # Answers that are locked right now are left for the next run: waiting for
  # them in another order than somebody else could block both.
  defp forget_all(query) do
    {:ok, count} =
      Repo.transaction(fn ->
        ids =
          from(r in OpenResponse,
            where: r.id in subquery(select(query, [r], r.id)),
            select: r.id,
            limit: @batch,
            lock: "FOR UPDATE SKIP LOCKED"
          )
          |> Repo.all()

        forget(ids)
        length(ids)
      end)

    if count > 0, do: forget_all(query)
  end

  defp step(what, fun) do
    fun.()
  rescue
    # Only the kind of error: its message could hold data of a person.
    error ->
      Logger.error("#{what} of open polls could not be deleted: #{inspect(error.__struct__)}")
  end
end
