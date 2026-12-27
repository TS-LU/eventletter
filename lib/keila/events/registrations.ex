defmodule Keila.Events.Registrations do
  @moduledoc """
  Open registration of an event (ADR 0031).

  Anyone can enter name and address on the public page. An email with a link
  goes to that address, and only the click on that page registers: then the
  contact is added (or found) and takes a place or a spot on the waiting list.

  To keep the form from being used to send unwanted emails, the email holds
  nothing the visitor typed, one address gets at most one confirmation email
  per event and hour, `@address_limit` per hour and `@address_day_limit` per
  day in all, an event at most `@event_limit`, a project `@project_limit` and
  the instance `@instance_limit` per hour. The sent emails are counted apart
  from the registrations, so confirming or deleting one frees nothing. The
  answer of the form never says whether an address is known.

  A contact that registration creates is marked: an email to all contacts
  leaves it out (see `audience_filter/1`), and it is in the contact group of
  the event.
  """
  use Keila.Repo
  import Ecto.Query
  require Logger

  alias Keila.Contacts.Contact
  alias Keila.Events
  alias Keila.Events.{Answers, Emails, EmailMessage, Event, Participant}
  alias Keila.Events.{Registration, RegistrationSend}
  alias Keila.Mailings.{Message, TransactionalMessage}
  alias Keila.{Privacy, ProjectSettings}

  use Gettext, backend: KeilaWeb.Gettext.Backend

  # Set on contacts that exist because of a registration only.
  @mark "registration_only"
  @registrations "registrations"
  @hours_valid 48
  @day 24 * 3600
  @event_limit 100
  @address_limit 3
  @address_day_limit 5
  @project_limit 300
  # A backstop for the whole instance, well above the limit of one project so
  # that one page cannot close the others.
  @instance_limit 1_000

  @doc "Hours a confirmation link can be used."
  def hours_valid, do: @hours_valid

  @doc """
  Whether the public page of the event takes registrations. The project must
  also have named who is responsible for the data (see `Keila.Privacy`), so a
  page closes when these fields are emptied later.
  """
  @spec open?(Event.t(), DateTime.t()) :: boolean()
  def open?(%Event{} = event, now \\ DateTime.utc_now()) do
    event.visibility == :public and event.state == :published and
      event.reply_mode != :info and not is_nil(event.sender_id) and
      before?(now, event.reply_deadline) and before?(now, event.starts_at) and
      Privacy.ready?(event.project_id)
  end

  defp before?(_now, nil), do: true
  defp before?(now, limit), do: DateTime.compare(now, limit) == :lt

  @doc "Whether no place is left and there is no waiting list."
  @spec full?(Event.t()) :: boolean()
  def full?(%Event{capacity: nil}), do: false
  def full?(%Event{waitlist_enabled: true}), do: false
  def full?(%Event{} = event), do: Events.places_taken(event) >= event.capacity

  @doc """
  Stores the registration and sends the confirmation email. Returns `:ok` also
  when the limit for emails is reached, so the page tells nothing about the
  address.
  """
  @spec request(Event.t(), map(), DateTime.t()) ::
          :ok | {:error, Ecto.Changeset.t() | :closed | :full}
  def request(%Event{} = event, params, now \\ DateTime.utc_now()) do
    settings = ProjectSettings.get_or_new(event.project_id)

    changeset =
      Registration.form_changeset(params,
        last_name_optional: settings.last_name_optional,
        consent_required: Privacy.art9_required?(settings)
      )

    cond do
      not open?(event, now) ->
        {:error, :closed}

      full?(event) ->
        {:error, :full}

      not changeset.valid? ->
        {:error, %{changeset | action: :insert}}

      true ->
        registration = Ecto.Changeset.apply_changes(changeset)
        registration = with_answers(registration, event, params)
        now = DateTime.truncate(now, :second)

        send_within_limits(event, registration, now)
    end
  end

  # Answers and guest names wait with the registration (ADR 0044).
  defp with_answers(registration, event, params) do
    guests = registration.guest_count |> max(0) |> min(event.max_guests)

    %{
      registration
      | answers: Answers.clean(event, params["answers"], params["consents"], params["seen"]),
        guest_names: Answers.clean_names(event, params["guest_names"], guests)
    }
  end

  # The limits are checked and counted under one lock, so parallel requests
  # cannot pass them. What could not be sent is not counted.
  defp send_within_limits(event, registration, now) do
    {:ok, reserved} =
      Repo.transaction(fn ->
        Repo.query!("SELECT pg_advisory_xact_lock(hashtext('events_registration_sends'))")

        may_send?(event, registration.email, now) &&
          Repo.insert!(%RegistrationSend{
            project_id: event.project_id,
            event_id: event.id,
            email_hash: email_hash(registration.email),
            inserted_at: now
          })
      end)

    if reserved, do: insert_and_send(event, registration, reserved, now), else: :ok
  end

  @doc "Removes expired registrations and counted emails older than a day."
  @spec purge(DateTime.t()) :: :ok
  def purge(now \\ DateTime.utc_now()) do
    {:ok, _} =
      Repo.transaction(fn ->
        {_, message_ids} =
          from(r in Registration, where: r.expires_at <= ^now, select: r.message_id)
          |> Repo.delete_all()

        ids = Enum.reject(message_ids || [], &is_nil/1)
        from(m in Message, where: m.id in ^ids) |> Repo.delete_all()
      end)

    day_ago = DateTime.add(now, -@day, :second)
    from(s in RegistrationSend, where: s.inserted_at <= ^day_ago) |> Repo.delete_all()
    :ok
  end

  defp may_send?(%Event{id: id, project_id: project_id}, email, now) do
    hour = from(s in RegistrationSend, where: s.inserted_at > ^DateTime.add(now, -3600, :second))
    day = from(s in RegistrationSend, where: s.inserted_at > ^DateTime.add(now, -@day, :second))
    hash = email_hash(email)
    of_event = where(hour, [s], s.event_id == ^id)

    cond do
      # A second click on the button of the form; nothing to report.
      Repo.exists?(where(of_event, [s], s.email_hash == ^hash)) ->
        false

      Repo.aggregate(where(hour, [s], s.email_hash == ^hash), :count) >= @address_limit or
          Repo.aggregate(where(day, [s], s.email_hash == ^hash), :count) >= @address_day_limit ->
        limit_reached(id, "for one address")

      Repo.aggregate(of_event, :count) >= @event_limit ->
        limit_reached(id, "of the event")

      Repo.aggregate(where(hour, [s], s.project_id == ^project_id), :count) >= @project_limit ->
        limit_reached(id, "of the project")

      Repo.aggregate(hour, :count) >= @instance_limit ->
        limit_reached(id, "of the instance")

      true ->
        true
    end
  end

  # Somebody may be filling the form by program; the operator should see it.
  defp limit_reached(event_id, which) do
    Logger.warning("Registration email of event #{event_id} not sent: limit #{which} reached")
    false
  end

  # Keyed, so that the table does not tell which addresses registered.
  defp email_hash(email),
    do: :crypto.mac(:hmac, :sha256, KeilaWeb.Endpoint.config(:secret_key_base), email)

  defp insert_and_send(event, registration, reserved, now) do
    case Repo.transaction(fn -> store_and_send(event, registration, now) end) do
      {:ok, _} ->
        :ok

      {:error, :delivery_failed} ->
        Repo.delete!(reserved)
        :ok
    end
  end

  defp store_and_send(event, registration, now) do
    token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)

    consent = consent_fields(registration, event, now)

    registration =
      %{
        registration
        | project_id: event.project_id,
          event_id: event.id,
          guest_count: registration.guest_count |> max(0) |> min(event.max_guests),
          token_hash: hash(token),
          expires_at: DateTime.add(now, @hours_valid * 3600, :second),
          inserted_at: now,
          updated_at: now
      }
      |> Map.merge(consent)
      |> Repo.insert!()

    deliver(event, registration, token)
  end

  # The ticked box is kept with the time, the wording version and the language
  # of the page, until the registration is confirmed or has expired.
  defp consent_fields(%{art9_consent: true}, event, now) do
    if Privacy.art9_required?(event.project_id) do
      %{
        art9_consent_at: now,
        consent_version: Privacy.consent_version(),
        consent_locale: Emails.locale(event)
      }
    else
      %{}
    end
  end

  defp consent_fields(_registration, _event, _now), do: %{}

  defp hash(token), do: :crypto.hash(:sha256, token)

  @doc "The registration of a confirmation link that can still be used."
  @spec get_by_token(term(), DateTime.t()) :: Registration.t() | nil
  def get_by_token(token, now \\ DateTime.utc_now())

  def get_by_token(token, now) when is_binary(token) do
    from(r in Registration, where: r.token_hash == ^hash(token) and r.expires_at > ^now)
    |> Repo.one()
  end

  def get_by_token(_token, _now), do: nil

  @doc """
  Confirms a registration: the contact is added to the project if its address
  is new (an existing contact keeps its data), gets a place or a spot on the
  waiting list, and an email with the personal link.
  """
  @spec confirm(String.t()) :: {:ok, Participant.t()} | {:error, atom()}
  def confirm(token) do
    Repo.transaction(fn ->
      # The event first, then the registration: the order in which an edit of
      # the event locks them, so the two cannot block each other.
      with event_id when not is_nil(event_id) <- event_id_of(token),
           %Event{} = event <- Events.get_event(event_id),
           # Open or not is decided on the event as it is under the lock
           event = lock_event(event),
           %Registration{} = registration <- lock_by_token(token),
           true <- open?(event) || {:error, :closed},
           true <- consent_valid?(event, registration) || {:error, :invalid},
           {:ok, contact} <- find_or_create_contact(registration, event),
           {:ok, participant} <- register(event, contact, registration) do
        participant = store_consent(participant, registration)
        :ok = Events.record_confirmation(event, participant)
        # Eventletter: the confirmation email goes with the sign-up, sent or not
        delete_message(registration.message_id)
        Repo.delete!(registration)
        Events.enqueue_pending_notifications(event)
        participant
      else
        {:error, reason} -> Repo.rollback(reason)
        nil -> Repo.rollback(:invalid)
      end
    end)
  end

  defp delete_message(nil), do: :ok

  defp delete_message(id) do
    Repo.delete_all(from(m in Message, where: m.id == ^id))
    :ok
  end

  defp consent_valid?(event, registration) do
    settings =
      from(s in ProjectSettings.Settings,
        where: s.project_id == ^event.project_id,
        lock: "FOR SHARE"
      )
      |> Repo.one()

    not is_nil(settings) and
      (not Privacy.art9_required?(settings) or
         (not is_nil(registration.art9_consent_at) and
            registration.consent_version == Privacy.consent_version()))
  end

  # The consent moves from the registration, which is deleted, to the participant.
  defp store_consent(participant, %Registration{art9_consent_at: nil}), do: participant

  defp store_consent(participant, %Registration{} = registration) do
    participant
    |> Ecto.Changeset.change(
      art9_consent_at: registration.art9_consent_at,
      consent_version: registration.consent_version,
      consent_withdrawn_at: nil
    )
    |> Repo.update!()
  end

  defp event_id_of(token) do
    from(r in Registration, where: r.token_hash == ^hash(token), select: r.event_id)
    |> Repo.one()
  end

  defp lock_by_token(token) do
    from(r in Registration,
      where: r.token_hash == ^hash(token) and r.expires_at > ^DateTime.utc_now(),
      lock: "FOR UPDATE"
    )
    |> Repo.one()
  end

  # Confirmations of one event run one after the other, so that the last place,
  # the contact and the group of the event exist only once.
  defp lock_event(%Event{id: id}) do
    from(e in Event, where: e.id == ^id, lock: "FOR NO KEY UPDATE") |> Repo.one!()
  end

  defp find_or_create_contact(%{project_id: project_id, email: email} = registration, event) do
    from(c in Contact,
      where: c.project_id == ^project_id and fragment("lower(?)", c.email) == ^email,
      limit: 1,
      # Two events can add to the data of one contact at the same time.
      lock: "FOR NO KEY UPDATE"
    )
    |> Repo.one()
    |> case do
      nil ->
        params =
          registration
          |> Map.take([:email, :first_name, :last_name])
          |> Map.put(:data, %{@mark => "yes", @registrations => [to_string(event.id)]})

        case Keila.Contacts.create_contact(project_id, params) do
          {:ok, contact} ->
            ensure_group(event)
            {:ok, contact}

          {:error, _changeset} ->
            {:error, :invalid}
        end

      %{data: %{@mark => "yes"}} = contact ->
        add_to_group(contact, event)

      contact ->
        {:ok, contact}
    end
  end

  # A contact that exists only through registrations is in the group of every
  # event it registered for. Other contacts keep their data as it is.
  defp add_to_group(%{data: data} = contact, event) do
    events = Enum.uniq(List.wrap(data[@registrations]) ++ [to_string(event.id)])
    ensure_group(event)

    contact
    |> Ecto.Changeset.change(data: Map.put(data, @registrations, events))
    |> Repo.update()
  end

  # The contacts that this event added, as a group that can be chosen.
  defp ensure_group(event) do
    filter = %{("data." <> @registrations) => to_string(event.id)}

    unless Enum.any?(
             Keila.Contacts.get_project_segments(event.project_id),
             &(&1.filter == filter)
           ) do
      name =
        Emails.with_event_locale(event, fn ->
          dgettext("events", "Registration %{title}", title: event.title)
        end)
        |> Emails.short_label()

      {:ok, _} =
        Keila.Contacts.create_segment(event.project_id, %{"name" => name, "filter" => filter})
    end
  end

  @doc """
  The filter of the contacts an email goes to. Contacts that only registered
  for an event are never part of it, with two exceptions: the group of an
  event goes to its own registrants until the event has ended, because they
  asked for messages about that event. After the event nothing goes to them
  any more through a campaign; a new invitation needs their new consent.
  """
  @spec audience_filter(Keila.Contacts.Segment.t() | nil, DateTime.t()) :: map()
  def audience_filter(segment, now \\ DateTime.utc_now())
  def audience_filter(nil, _now), do: without_registrants()

  def audience_filter(segment, now) do
    filter = segment.filter || %{}

    if event_group_open?(filter, now),
      do: filter,
      else: %{"$and" => [filter, without_registrants()]}
  end

  defp without_registrants, do: %{"$not" => %{("data." <> @mark) => "yes"}}

  # The group that `ensure_group/1` creates: one event, nothing else.
  defp event_group_open?(%{"data.registrations" => id} = filter, now)
       when map_size(filter) == 1 do
    with {:ok, event_id} <- Event.Id.cast(id),
         %Event{} = event <- Events.get_event(event_id) do
      DateTime.compare(now, event.ends_at || event.starts_at) == :lt
    else
      _ -> false
    end
  end

  defp event_group_open?(_filter, _now), do: false

  @doc "Whether a contact exists only because of a registration for an event."
  @spec registration_only?(Contact.t()) :: boolean()
  def registration_only?(%Contact{data: %{@mark => "yes"}}), do: true
  def registration_only?(_contact), do: false

  defp register(event, contact, registration) do
    participant =
      Repo.get_by(Participant, event_id: event.id, contact_id: contact.id) ||
        Repo.insert!(
          Participant.creation_changeset(%{
            project_id: event.project_id,
            event_id: event.id,
            contact_id: contact.id,
            state: :pending
          })
        )

    Events.reply(participant, :accept,
      guests: registration.guest_count,
      answers: {:stored, registration.answers, registration.guest_names}
    )
  end

  # Sent at once and not through the outbox: there is no participant yet.
  defp deliver(event, registration, token) do
    template = EmailMessage.template(event)
    colors = if template, do: Emails.template_colors(template.assigns), else: %{}
    url = KeilaWeb.Router.Helpers.public_registration_url(KeilaWeb.Endpoint, :confirm, token)

    content =
      Emails.with_event_locale(event, fn ->
        Emails.render(
          dgettext("events", "Please confirm: %{title}", title: event.title),
          [
            # Nothing the visitor typed goes into this email: the address may
            # belong to somebody else.
            {:paragraphs, dgettext("events", "Hello,")},
            {:paragraphs,
             dgettext(
               "events",
               "somebody, probably you, entered this address to register. Please confirm with the button."
             )},
            {:paragraphs,
             dgettext(
               "events",
               "Without your confirmation, we delete the details after %{hours} hours, and you are not registered. If this was not you, ignore this message. Responsible: %{controller}.",
               hours: @hours_valid,
               controller: Privacy.controller_line(ProjectSettings.get_or_new(event.project_id))
             )},
            {:event, event},
            {:button, dgettext("events", "Confirm registration"), url,
             dgettext("events", "The link can be used for %{count} hours.", count: @hours_valid)}
          ],
          colors
        )
      end)
      |> Emails.with_closing(event.project_id, template)

    params =
      event
      |> EmailMessage.content_params(template, nil, content)
      |> Map.delete("contact_id")
      |> Map.put("recipient_email", registration.email)

    case TransactionalMessage.deliver(event.project_id, params) do
      {:ok, message} ->
        registration |> Ecto.Changeset.change(message_id: message.id) |> Repo.update!()
        link = Keila.Mailings.get_unsubscribe_link(event.project_id, message.id)

        message
        |> Ecto.Changeset.change(
          text_body: content.text_body,
          html_body:
            String.replace(message.html_body, EmailMessage.unsubscribe_placeholder(), link)
        )
        |> Repo.update!()

      {:error, reason} ->
        # An invalid message holds the address, so only the kind is logged
        kind = if is_struct(reason, Ecto.Changeset), do: :invalid_message, else: reason
        Logger.warning("Registration email not sent: #{inspect(kind)}")
        Repo.rollback(:delivery_failed)
    end
  end

  @doc """
  Withdraws the consent of a participant (Art. 7(3) GDPR). The person is
  signed out of the event, the time of the withdrawal is kept, and the name
  and address are erased at once when the person exists in the project only
  because of registrations. It works also after the deadlines of the event.
  """
  @spec withdraw(Participant.t()) :: :ok
  def withdraw(%Participant{} = participant) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    {:ok, participant} =
      Repo.transaction(fn ->
        participant = Repo.get!(Participant, participant.id)

        participant =
          participant
          |> Ecto.Changeset.change(
            art9_consent_at: nil,
            consent_version: nil,
            consent_withdrawn_at: now,
            # Old personal links stop; signing up again asks for consent again
            link_version: participant.link_version + 1
          )
          |> Repo.update!()

        # Also after a deadline: the sign-out must not be refused
        :ok = Events.sign_out(participant)
        participant
      end)

    update_registration_contact(participant)
    :ok
  end

  defp update_registration_contact(%Participant{contact_id: nil}), do: :ok

  defp update_registration_contact(participant) do
    Repo.transaction(fn ->
      contact =
        from(c in Contact,
          where: c.id == ^participant.contact_id and c.project_id == ^participant.project_id,
          lock: "FOR NO KEY UPDATE"
        )
        |> Repo.one()

      if registration_only?(contact) do
        if other_active_registration?(contact) do
          events =
            List.delete(List.wrap(contact.data[@registrations]), to_string(participant.event_id))

          contact
          |> Ecto.Changeset.change(data: Map.put(contact.data, @registrations, events))
          |> Repo.update!()
        else
          erase_contact(contact)
        end
      end
    end)
  end

  defp other_active_registration?(%Contact{id: id}) do
    from(p in Participant,
      where: p.contact_id == ^id and p.state not in ^[:declined, :cancelled_by_organiser]
    )
    |> Repo.exists?()
  end

  # The contact goes at once, without the copy that the trash would keep, and
  # so do the emails of the registration in the send log.
  defp erase_contact(%Contact{} = contact) do
    email = String.downcase(contact.email || "")

    Repo.transaction(fn ->
      from(m in Message,
        where:
          m.project_id == ^contact.project_id and
            (m.contact_id == ^contact.id or fragment("lower(?)", m.recipient_email) == ^email)
      )
      |> Repo.delete_all()

      from(c in Contact, where: c.id == ^contact.id) |> Repo.delete_all()
    end)

    :ok
  end

  @doc """
  Erases the data of people who registered through the open registration once
  the retention period after their last event is over (ADR 0032). Returns the
  number of contacts erased. Counts of participants stay, anonymous.
  """
  @spec erase_expired(DateTime.t()) :: non_neg_integer()
  def erase_expired(now \\ DateTime.utc_now()) do
    from(c in Contact,
      join: p in Participant,
      on: p.contact_id == c.id,
      join: e in Event,
      on: e.id == p.event_id,
      where: fragment("?->>'registration_only' = 'yes'", c.data),
      group_by: [c.project_id, c.id],
      select: {c.project_id, c.id, type(max(coalesce(e.ends_at, e.starts_at)), :utc_datetime)}
    )
    |> Repo.all()
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.reduce(0, fn {project_id, rows}, total ->
      months = Privacy.retention_months(project_id)

      total +
        Enum.count(rows, fn {_, id, latest} ->
          DateTime.compare(now, add_months(latest, months)) == :gt and
            erase_if_still_expired(id, now)
        end)
    end)
  end

  defp erase_if_still_expired(id, now) do
    {:ok, removed?} =
      Repo.transaction(fn ->
        contact = Repo.one(from(c in Contact, where: c.id == ^id, lock: "FOR UPDATE"))

        if registration_only?(contact) and expired?(contact, now) do
          erase_contact(contact)
          true
        else
          false
        end
      end)

    removed?
  end

  # Every event of the contact is over and the period of the project has passed.
  defp expired?(%Contact{} = contact, now) do
    ends =
      from(p in Participant,
        join: e in Event,
        on: e.id == p.event_id,
        where: p.contact_id == ^contact.id,
        select: {e.ends_at, e.starts_at}
      )
      |> Repo.all()
      |> Enum.map(fn {ends_at, starts_at} -> ends_at || starts_at end)

    months = Privacy.retention_months(contact.project_id)

    ends != [] and
      Enum.all?(ends, fn ends_at ->
        DateTime.compare(now, add_months(ends_at, months)) == :gt
      end)
  end

  @doc false
  def add_months(%DateTime{} = datetime, months) do
    date = DateTime.to_date(datetime)
    total = date.year * 12 + (date.month - 1) + months
    year = div(total, 12)
    month = rem(total, 12) + 1
    day = min(date.day, Date.days_in_month(Date.new!(year, month, 1)))
    {:ok, naive} = NaiveDateTime.new(Date.new!(year, month, day), DateTime.to_time(datetime))
    DateTime.from_naive!(naive, "Etc/UTC")
  end
end
