defmodule Keila.CampaignResends do
  @moduledoc """
  Sends a campaign that was already sent to more recipients, for example to
  members who joined later or were missing from the segment.

  The resend uses the same campaign: new messages are added to it and go
  through Keila's own rendering and delivery, so content, files, tracking
  and statistics stay in one place. Nobody gets the campaign twice: contacts
  that already have a message of the campaign and contacts whose address
  already received it are left out.

  Contacts that got the campaign at an address that has changed since are
  listed separately (`changed_addresses/1`); the organiser can choose to send
  it again to their new address.
  """
  use Keila.Repo
  import Ecto.Query

  alias Keila.CampaignResends.Resend
  alias Keila.Contacts.Contact
  alias Keila.Mailings.{Campaign, Message, MessageAttachment}

  @max_addresses 500

  @type selection :: %{
          optional(:segment_id) => String.t() | nil,
          optional(:emails) => [String.t()]
        }

  @doc "Maximum number of addresses that can be entered by hand."
  def max_addresses, do: @max_addresses

  @doc """
  True if more recipients can be added: the campaign has been sent and all
  its messages are out of the queue for rendering.
  """
  @spec allowed?(Campaign.t()) :: boolean()
  def allowed?(%Campaign{sent_at: nil}), do: false
  def allowed?(%Campaign{sender_id: nil}), do: false

  def allowed?(%Campaign{id: id}) do
    not Repo.exists?(from(m in Message, where: m.campaign_id == ^id and m.status == :unrendered))
  end

  @doc """
  Splits a text of addresses (separated by line breaks, commas, semicolons
  or spaces) into a list of trimmed, lower-case addresses without
  duplicates.
  """
  @spec parse_emails(String.t() | nil) :: [String.t()]
  def parse_emails(nil), do: []

  def parse_emails(text) do
    text
    |> String.split(~r/[\s,;]+/u, trim: true)
    |> Enum.map(&(&1 |> String.trim() |> String.downcase()))
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  @doc """
  Works out who would receive the campaign for a selection.

  Returns a map with
  * `:recipients` – active contacts of the selection that never got the
    campaign, sorted by name
  * `:already` – contacts of the selection that already got it
  * `:unknown` – entered addresses that are no active contact of the project
  """
  @spec preview(Campaign.t(), selection()) :: %{
          recipients: [Contact.t()],
          already: [Contact.t()],
          unknown: [String.t()]
        }
  def preview(%Campaign{} = campaign, selection) do
    emails = Enum.take(selection[:emails] || [], @max_addresses)
    selected = selected_contacts(campaign, selection[:segment_id], emails)

    received_ids = received_contact_ids(campaign)
    received_emails = received_emails(campaign)

    {already, recipients} =
      Enum.split_with(selected, fn contact ->
        MapSet.member?(received_ids, contact.id) or
          MapSet.member?(received_emails, normalize(contact.email))
      end)

    known = MapSet.new(selected, &normalize(&1.email))

    %{
      recipients: recipients,
      already: already,
      unknown: Enum.reject(emails, &MapSet.member?(known, &1))
    }
  end

  @doc """
  Contacts that received the campaign at an address that has changed since.
  Each entry has `:contact`, `:old_email` and `:new_email`. Contacts whose new
  address already got the campaign are left out.
  """
  @spec changed_addresses(Campaign.t(), [Contact.t()]) :: [
          %{contact: Contact.t(), old_email: String.t(), new_email: String.t()}
        ]
  def changed_addresses(%Campaign{id: campaign_id} = campaign, selected \\ []) do
    selected_ids = MapSet.new(selected, & &1.id)
    received_emails = received_emails(campaign)

    from(m in Message,
      join: c in Contact,
      on: c.id == m.contact_id,
      where: m.campaign_id == ^campaign_id and c.status == :active,
      where: not is_nil(m.recipient_email),
      where: fragment("lower(?) <> lower(?)", m.recipient_email, c.email),
      order_by: [asc: c.last_name, asc: c.first_name, asc: c.email],
      select: {c, m.recipient_email}
    )
    |> Repo.all()
    |> Enum.uniq_by(fn {contact, _old} -> contact.id end)
    |> Enum.reject(fn {contact, _old} ->
      MapSet.member?(received_emails, normalize(contact.email)) or
        (Keila.Events.Registrations.registration_only?(contact) and
           not MapSet.member?(selected_ids, contact.id))
    end)
    |> Enum.map(fn {contact, old} ->
      %{contact: contact, old_email: old, new_email: contact.email}
    end)
  end

  @doc """
  Sends the campaign to the contacts of the selection that never got it,
  and to the contacts in `changed_contact_ids` at their new address.

  Returns `{:ok, resend}` or `{:error, reason}` with reason `:not_allowed`,
  `:no_recipients` or a credits error of Keila.
  """
  @spec send(Campaign.t(), selection(), [String.t()], {:user, term()} | nil) ::
          {:ok, Resend.t()} | {:error, atom()}
  def send(%Campaign{} = campaign, selection, changed_contact_ids \\ [], actor \\ nil) do
    Repo.transaction(
      fn ->
        campaign = lock!(campaign)
        if not allowed?(campaign), do: Repo.rollback(:not_allowed)

        %{recipients: recipients, already: already} = preview(campaign, selection)
        changed = changed_contacts(campaign, changed_contact_ids, recipients, already)
        contacts = recipients ++ changed

        if contacts == [], do: Repo.rollback(:no_recipients)

        message_ids = insert_messages(campaign, Enum.map(contacts, & &1.id))
        attach_files(campaign, message_ids)
        consume_credits(campaign, length(message_ids))

        Keila.Mailings.CampaignRenderWorker.new(%{"campaign_id" => campaign.id})
        |> Oban.insert!()

        record!(campaign, selection, length(recipients), length(changed), actor)
      end,
      timeout: 60_000
    )
  end

  @doc "Earlier resends of a campaign, newest first."
  @spec list(Campaign.t()) :: [Resend.t()]
  def list(%Campaign{id: campaign_id}) do
    from(r in Resend,
      where: r.campaign_id == ^campaign_id,
      order_by: [desc: r.inserted_at, desc: r.id]
    )
    |> Repo.all()
  end

  # ---------------------------------------------------------------------------

  defp selected_contacts(campaign, segment_id, emails) do
    (segment_contacts(campaign, segment_id) ++ email_contacts(campaign, emails))
    |> Enum.uniq_by(& &1.id)
    |> Enum.sort_by(&{&1.last_name || "", &1.first_name || "", normalize(&1.email)})
  end

  defp segment_contacts(_campaign, segment_id) when segment_id in [nil, ""], do: []

  defp segment_contacts(campaign, segment_id) do
    case Keila.Contacts.get_project_segment(campaign.project_id, segment_id) do
      nil ->
        []

      segment ->
        segment_filter = Keila.Events.Registrations.audience_filter(segment)
        filter = %{"$and" => [segment_filter, %{"status" => "active"}]}

        from(c in Contact, where: c.project_id == ^campaign.project_id)
        |> Keila.Contacts.Query.apply(filter: filter)
        |> Repo.all()
    end
  rescue
    FunctionClauseError -> []
    Ecto.Query.CastError -> []
  end

  defp email_contacts(_campaign, []), do: []

  defp email_contacts(campaign, emails) do
    from(c in Contact,
      where: c.project_id == ^campaign.project_id and c.status == :active,
      where: fragment("lower(?)", c.email) in ^emails
    )
    |> Repo.all()
    |> Enum.reject(&Keila.Events.Registrations.registration_only?/1)
  end

  defp received_contact_ids(%Campaign{id: campaign_id}) do
    from(m in Message,
      where: m.campaign_id == ^campaign_id and not is_nil(m.contact_id),
      select: m.contact_id,
      distinct: true
    )
    |> Repo.all()
    |> MapSet.new()
  end

  defp received_emails(%Campaign{id: campaign_id}) do
    from(m in Message,
      where: m.campaign_id == ^campaign_id and not is_nil(m.recipient_email),
      select: fragment("lower(?)", m.recipient_email),
      distinct: true
    )
    |> Repo.all()
    |> MapSet.new()
  end

  defp changed_contacts(_campaign, [], _recipients, _already), do: []

  defp changed_contacts(campaign, ids, recipients, already) do
    ids = MapSet.new(ids, &to_string/1)
    taken = MapSet.new(recipients, &normalize(&1.email))

    campaign
    |> changed_addresses(already)
    |> Enum.map(& &1.contact)
    |> Enum.filter(&MapSet.member?(ids, to_string(&1.id)))
    |> Enum.reject(&MapSet.member?(taken, normalize(&1.email)))
  end

  defp insert_messages(campaign, contact_ids) do
    now = DateTime.utc_now(:second)

    rows =
      Enum.map(contact_ids, fn contact_id ->
        %{
          project_id: campaign.project_id,
          campaign_id: campaign.id,
          sender_id: campaign.sender_id,
          contact_id: contact_id,
          status: :unrendered,
          inserted_at: now,
          updated_at: now
        }
      end)

    rows
    |> Enum.chunk_every(1_000)
    |> Enum.flat_map(fn batch ->
      {_count, ids} = Repo.insert_all(Message, batch, returning: [:id])
      Enum.map(ids, & &1.id)
    end)
  end

  # Same files as the first sending (ADR 0005): one row per new message and
  # file, in the same order.
  defp attach_files(campaign, message_ids) do
    files = Keila.Mailings.CampaignAttachments.list(campaign)
    now = DateTime.utc_now(:second)

    rows =
      for message_id <- message_ids, {file, position} <- Enum.with_index(files) do
        %{
          message_id: message_id,
          file_id: file.id,
          filename: file.filename,
          content_type: file.content_type,
          position: position,
          inserted_at: now
        }
      end

    rows
    |> Enum.chunk_every(1_000)
    |> Enum.each(&Repo.insert_all(MessageAttachment, &1))

    :ok
  end

  defp consume_credits(campaign, count) do
    if Keila.Accounts.credits_enabled?() do
      account = Keila.Accounts.get_project_account(campaign.project_id)

      if Keila.Accounts.consume_credits(account.id, count) == :error do
        Repo.rollback(:insufficient_credits)
      end
    end

    :ok
  end

  defp record!(campaign, selection, recipients_count, changed_count, actor) do
    segment =
      case selection[:segment_id] do
        id when id in [nil, ""] -> nil
        id -> safe_segment(campaign.project_id, id)
      end

    %Resend{
      project_id: campaign.project_id,
      campaign_id: campaign.id,
      user_id: user_id(actor),
      segment_id: segment && segment.id,
      segment_name: segment && segment.name,
      recipients_count: recipients_count + changed_count,
      changed_addresses_count: changed_count
    }
    |> Repo.insert!()
  end

  defp safe_segment(project_id, id) do
    Keila.Contacts.get_project_segment(project_id, id)
  rescue
    _ -> nil
  end

  defp user_id({:user, id}), do: id
  defp user_id(_), do: nil

  defp lock!(campaign) do
    from(c in Campaign, where: c.id == ^campaign.id, lock: "FOR NO KEY UPDATE")
    |> Repo.one!()
  end

  defp normalize(nil), do: ""
  defp normalize(email), do: email |> String.trim() |> String.downcase()
end
