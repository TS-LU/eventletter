defmodule Keila.Events.SendCheck do
  @moduledoc """
  The check shown before invitations, updates or a manual reminder are sent
  (ADR 0009, steps 1 and 2).

  It counts the recipients, names a few of them and the segments they came
  from, and runs checks. A check with result `:error` stops the sending; a
  `:warning` has to be confirmed. Sending again is never blocked, only
  reported.
  """

  use Keila.Repo
  import Ecto.Query

  alias Keila.Events.{AuditEntry, Event, Notification, Participant}

  @kinds [:invitation, :update, :reminder]
  @sample_size 3

  # Words that announce a file in the text, in the languages of the event
  # emails. Matched case-insensitively as parts of words.
  # A plain list: in ~w an escaped space splits the words all the same.
  @attachment_words [
    "attach",
    "anhang",
    "anlage",
    "beigefügt",
    "pièce jointe",
    "en annexe",
    "ci-joint",
    "bäilag"
  ]

  defmodule Check do
    @moduledoc false
    defstruct [:key, :result]
  end

  defstruct kind: :invitation,
            count: 0,
            samples: [],
            sources: [],
            sender: nil,
            language: nil,
            checks: [],
            previous: nil

  @type t :: %__MODULE__{}

  @doc "Kinds of sending that have a check."
  def kinds, do: @kinds

  @doc "Parses a kind from a request parameter, defaulting to `:invitation`."
  @spec parse_kind(String.t() | nil) :: atom()
  def parse_kind(value), do: Enum.find(@kinds, :invitation, &(to_string(&1) == value))

  @doc "Builds the check for sending `kind` now."
  @spec build(Event.t(), atom(), DateTime.t()) :: t()
  def build(%Event{} = event, kind, now \\ DateTime.utc_now()) when kind in @kinds do
    recipients = recipients(event, kind, now)

    %__MODULE__{
      kind: kind,
      count: length(recipients),
      samples: recipients |> Enum.take(@sample_size) |> Enum.map(&display_name(&1.contact)),
      sources: sources(event),
      sender: sender(event),
      language: event.language,
      checks: checks(event, kind, recipients, now),
      previous: previous(event, kind)
    }
  end

  @doc "True if no check stops the sending."
  @spec sendable?(t()) :: boolean()
  def sendable?(%__MODULE__{checks: checks}), do: not Enum.any?(checks, &(&1.result == :error))

  @doc "True if a check has a warning that must be confirmed."
  @spec warnings?(t()) :: boolean()
  def warnings?(%__MODULE__{checks: checks}), do: Enum.any?(checks, &(&1.result == :warning))

  @doc """
  True if sending may go ahead: nothing stops it, and warnings, if any, are
  confirmed.
  """
  @spec allowed?(t(), boolean()) :: boolean()
  def allowed?(%__MODULE__{} = check, warnings_confirmed?),
    do: sendable?(check) and (warnings_confirmed? or not warnings?(check))

  # ---------------------------------------------------------------------------

  # Same selection as `Keila.Events.send_invitations/2`, `send_updates/2`
  # and `Keila.Events.Reminders.remind_now/2`.
  defp recipients(event, :reminder, now),
    do: Keila.Events.Reminders.manual_recipients(event, now)

  defp recipients(event, :invitation, _now) do
    invited =
      from(n in Notification,
        where: n.event_id == ^event.id and n.kind in [:invitation, :confirmation],
        select: n.participant_id
      )

    event
    |> base_query()
    |> where([p], p.state != :cancelled_by_organiser and p.id not in subquery(invited))
    |> where([p], p.contact_id in subquery(Keila.Events.invitation_contact_ids(event)))
    |> Repo.all()
  end

  defp recipients(event, :update, _now) do
    event
    |> base_query()
    |> where([p], p.state not in [:declined, :cancelled_by_organiser])
    |> Repo.all()
  end

  defp base_query(%Event{id: event_id}) do
    from(p in Participant,
      join: c in assoc(p, :contact),
      where: p.event_id == ^event_id,
      order_by: [asc: c.last_name, asc: c.first_name, asc: c.email],
      preload: [contact: c]
    )
  end

  defp sources(%Event{id: event_id}) do
    from(a in AuditEntry,
      where: a.event_id == ^event_id and a.action == "participants_added",
      where: not is_nil(a.old_state),
      order_by: [asc: a.inserted_at],
      select: a.old_state
    )
    |> Repo.all()
    |> Enum.flat_map(&String.split(&1, ", "))
    |> Enum.uniq()
  end

  defp sender(%Event{sender_id: nil}), do: nil

  defp sender(%Event{project_id: project_id, sender_id: sender_id}) do
    case Keila.Mailings.get_project_sender(project_id, sender_id) do
      nil -> nil
      sender -> sender.from_email
    end
  end

  defp checks(event, kind, recipients, now) do
    [
      %Check{key: :recipients, result: if(recipients == [], do: :error, else: :ok)},
      %Check{key: :sender, result: if(sender(event), do: :ok, else: :error)},
      %Check{key: :start_in_future, result: start_result(event, now)},
      %Check{key: :weekday, result: :ok},
      %Check{key: :deadlines, result: deadline_result(event)},
      %Check{key: :attachments, result: attachment_result(event, kind)}
    ]
  end

  defp start_result(%Event{starts_at: nil}, _now), do: :error

  defp start_result(%Event{starts_at: starts_at}, now),
    do: if(DateTime.compare(starts_at, now) == :gt, do: :ok, else: :error)

  defp deadline_result(%Event{starts_at: starts_at} = event) do
    [event.reply_deadline, event.change_deadline]
    |> Enum.reject(&is_nil/1)
    |> Enum.all?(&(starts_at && DateTime.compare(&1, starts_at) != :gt))
    |> if(do: :ok, else: :error)
  end

  defp attachment_result(event, _kind) do
    mentions? = mentions_attachment?([event.invitation_text, event.description])
    files? = Repo.exists?(from(a in Keila.Events.Attachment, where: a.event_id == ^event.id))

    if mentions? and not files?, do: :warning, else: :ok
  end

  @doc """
  True if one of the texts announces a file ("attached", "Anhang",
  "ci-joint", ...).
  """
  @spec mentions_attachment?([String.t() | nil]) :: boolean()
  def mentions_attachment?(texts) do
    text = texts |> Enum.reject(&is_nil/1) |> Enum.join(" ") |> String.downcase()
    Enum.any?(@attachment_words, &String.contains?(text, &1))
  end

  # The last time the same kind of email went out for this event.
  defp previous(%Event{id: event_id}, kind) do
    action =
      case kind do
        :invitation -> "invitations_sent"
        :update -> "updates_sent"
        :reminder -> "reminders_sent"
      end

    from(a in AuditEntry,
      where: a.event_id == ^event_id and a.action == ^action,
      order_by: [desc: a.inserted_at, desc: a.id],
      limit: 1
    )
    |> Repo.one()
    |> case do
      nil -> nil
      entry -> %{at: entry.inserted_at, count: String.to_integer(entry.new_state || "0")}
    end
  end

  defp display_name(contact) do
    [contact.first_name, contact.last_name]
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.join(" ")
    |> case do
      "" -> contact.email
      name -> name
    end
  end
end
