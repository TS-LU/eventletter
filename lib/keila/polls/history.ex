defmodule Keila.Polls.History do
  @moduledoc """
  What organisers changed on a poll, and when (Eventletter).

  Only actions of organisers are recorded, with the names of the changed
  settings and never their old or new values. Nothing about answers is
  recorded: neither when somebody answered nor what an organiser entered for
  somebody. In an anonymous poll, such times could point at a person.

  Entries are removed after twelve months, and with their poll.
  """

  use Keila.Repo
  alias Keila.Polls.{HistoryEntry, Poll}

  @retention_days 365
  @listed 50

  # The migration that added the history
  @migration 20_270_101_005_500

  @actions ~w(created edited opened closed date_fixed archived event_created
              invitees_added invitee_removed invitations_sent reminder_sent link_renewed)

  @fields [
    :title,
    :description,
    :location,
    :online_meeting_url,
    :closes_at,
    :time_zone,
    :language,
    :signatur,
    :anonymous,
    :show_names,
    :reminders_enabled,
    :allow_remarks,
    :allow_maybe,
    :notify_organizers,
    :max_choices,
    :results_hidden,
    :sender_id,
    :template_id,
    :event_id
  ]

  # What an organiser chooses for an open date poll. The other columns of its
  # settings are kept by EventLetter and tell about answers.
  @open_fields [
    :show_totals,
    :retention_days,
    :retention_reason,
    :max_responses,
    :sensitive_answer
  ]

  @doc "Days an entry is kept."
  def retention_days, do: @retention_days

  @doc "Records an action of a signed-in organiser. Other actors are not recorded."
  @spec record(Poll.t(), Keila.Events.actor(), String.t(), map()) :: :ok
  def record(poll, actor, action, details \\ %{})

  def record(%Poll{id: poll_id}, {:user, user_id}, action, details) when action in @actions do
    Repo.insert!(%HistoryEntry{
      poll_id: poll_id,
      user_id: user_id,
      action: action,
      details: details
    })

    :ok
  end

  def record(%Poll{}, _actor, action, _details) when action in @actions, do: :ok

  @doc "Records an action on several people or emails; nothing when there were none."
  @spec record_count(Poll.t(), Keila.Events.actor(), String.t(), non_neg_integer()) :: :ok
  def record_count(_poll, _actor, _action, 0), do: :ok
  def record_count(poll, actor, action, count), do: record(poll, actor, action, %{count: count})

  @doc """
  Records what saving a poll changed. Both polls need their options. Saving
  without a change records nothing. `open` holds the settings of an open date
  poll before and after saving, `nil` for a poll with invited people.
  """
  @spec record_edit(Poll.t(), Poll.t(), Keila.Events.actor(), {struct() | nil, struct() | nil}) ::
          :ok
  def record_edit(%Poll{} = before, %Poll{} = saved, actor, open \\ {nil, nil}) do
    changes = changes(before, saved)

    case %{changes | fields: changes.fields ++ open_fields(open)} do
      %{fields: [], added: 0, removed: 0, changed: 0} -> :ok
      changes -> record(saved, actor, "edited", changes)
    end
  end

  defp changes(before, saved) do
    old = Map.new(before.options, &{&1.id, option_value(&1)})
    new = Map.new(saved.options, &{&1.id, option_value(&1)})

    %{
      fields:
        for field <- @fields,
            value(Map.get(before, field)) != value(Map.get(saved, field)) do
          Atom.to_string(field)
        end,
      added: Enum.count(new, fn {id, _} -> not Map.has_key?(old, id) end),
      removed: Enum.count(old, fn {id, _} -> not Map.has_key?(new, id) end),
      changed: Enum.count(old, fn {id, value} -> Map.get(new, id, value) != value end)
    }
  end

  defp open_fields({nil, nil}), do: []

  defp open_fields({%{} = before, %{} = saved}) do
    for field <- @open_fields,
        value(Map.get(before, field)) != value(Map.get(saved, field)) do
      Atom.to_string(field)
    end
  end

  # From invited people to everybody with the link, or back
  defp open_fields(_audience), do: ["audience"]

  defp option_value(option),
    do:
      {value(option.starts_at), value(option.ends_at), option.all_day, value(option.label),
       option.capacity}

  # The form shows times to the minute and sends Windows line ends.
  defp value(%DateTime{} = time), do: div(DateTime.to_unix(time), 60)
  defp value(text) when is_binary(text), do: String.replace(text, "\r\n", "\n")
  defp value(value), do: value

  @doc """
  The newest entries of a poll with their users, and whether there are older
  ones that are not listed.
  """
  @spec list(Poll.t(), DateTime.t()) :: {[HistoryEntry.t()], boolean()}
  def list(%Poll{id: poll_id}, now \\ DateTime.utc_now()) do
    entries =
      from(e in HistoryEntry,
        where: e.poll_id == ^poll_id and e.inserted_at >= ^cutoff(now),
        order_by: [desc: e.inserted_at, desc: e.id],
        limit: ^(@listed + 1),
        preload: :user
      )
      |> Repo.all()

    {Enum.take(entries, @listed), length(entries) > @listed}
  end

  @doc """
  For a poll that is older than the history: since when changes are recorded.
  """
  @spec recorded_since(Poll.t()) :: Date.t() | nil
  def recorded_since(%Poll{inserted_at: created_at}) do
    started_at =
      from(s in "schema_migrations",
        where: s.version == @migration,
        select: type(s.inserted_at, :naive_datetime)
      )
      |> Repo.one!()
      |> DateTime.from_naive!("Etc/UTC")

    if DateTime.compare(created_at, DateTime.truncate(started_at, :second)) == :lt,
      do: DateTime.to_date(started_at)
  end

  @doc "Removes the entries that are older than the retention period."
  @spec purge(DateTime.t()) :: non_neg_integer()
  def purge(now \\ DateTime.utc_now()) do
    {count, _} =
      from(e in HistoryEntry, where: e.inserted_at < ^cutoff(now))
      |> Repo.delete_all()

    count
  end

  defp cutoff(now),
    do: now |> DateTime.add(-@retention_days, :day) |> DateTime.truncate(:second)
end
