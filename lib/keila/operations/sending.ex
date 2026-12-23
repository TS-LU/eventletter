defmodule Keila.Operations.Sending do
  @moduledoc """
  Holds the sending of the whole instance (ADR 0036).

  While sending is held, no email of a project leaves the instance: newsletters,
  single emails, invitations and reminders of events and polls stay in the
  queue. System emails (sign-in, second factor, password, notices to
  administrators) are still sent.

  Scheduled newsletters whose time passes during a hold are not sent on their
  own afterwards, unless that is chosen when sending is released.
  """

  import Ecto.Query
  alias Keila.Auth
  alias Keila.Mailings.Campaign
  alias Keila.Operations.SendingState
  alias Keila.Repo

  @id 1
  @on_resume [:keep_paused, :send_missed, :skip_missed]

  def on_resume_choices(), do: @on_resume

  @doc "The current state. Without a stored state sending is open."
  @spec state() :: SendingState.t()
  def state(), do: Repo.get(SendingState, @id) || %SendingState{id: @id}

  # Nothing is sent in maintenance either; the stored state stays as it is.
  def held?(),
    do:
      Repo.exists?(from s in SendingState, where: s.id == @id and s.held) or
        Keila.Operations.Maintenance.enabled?()

  @doc "The state as the instance interface shows it."
  def view(%SendingState{} = state \\ state()) do
    %{
      state: if(state.held, do: "held", else: "open"),
      reason: state.reason,
      since: state.since,
      set_by: state.set_by,
      start_held: start_held?()
    }
  end

  @doc """
  Holds sending. `set_by` says who did it (the hint of a key, or "start").
  Holding held sending changes nothing and returns `:unchanged`.
  """
  @spec hold(String.t() | nil, String.t()) :: {:ok | :unchanged, SendingState.t()}
  def hold(reason, set_by) do
    change(fn
      %{held: true} = state ->
        {:unchanged, state}

      state ->
        {:ok,
         save(state, %{
           held: true,
           reason: reason && String.slice(reason, 0, 200),
           since: DateTime.utc_now(:second),
           set_by: set_by
         })}
    end)
    |> notify(:held)
  end

  @doc """
  Releases sending. `on_resume` says what happens to newsletters that were due:

  - `:keep_paused` (default): they wait for a person to send, reschedule or
    unschedule them
  - `:send_missed`: they are sent now
  - `:skip_missed`: their time is removed, they are drafts again
  """
  @spec release(:keep_paused | :send_missed | :skip_missed) ::
          {:ok | :unchanged, SendingState.t()}
  def release(on_resume \\ :keep_paused) when on_resume in @on_resume do
    change(fn
      %{held: false} = state ->
        {:unchanged, state}

      state ->
        missed = settle(on_resume, state.missed)

        {:ok,
         save(state, %{
           held: false,
           reason: nil,
           since: nil,
           set_by: nil,
           missed: missed
         })}
    end)
    |> notify(:released)
  end

  @doc """
  Makes the newsletters that are due now wait for a person, as after a release
  with `:keep_paused`. Held sending decides about them itself when released.
  """
  def keep_due_waiting() do
    change(fn
      %{held: true} = state ->
        {:unchanged, state}

      state ->
        {:ok, save(state, %{missed: settle(:keep_paused, state.missed)})}
    end)
  end

  @doc """
  `SENDING_START_HELD`: every start of the instance begins with held sending.

  It runs in the supervision tree after the database and before the job queues
  (see `child_spec/1`), so that nothing can leave in between.
  """
  def hold_at_start() do
    if start_held?(), do: hold("start", "start")
    :ignore
  end

  def child_spec(_),
    do: %{id: __MODULE__, start: {__MODULE__, :hold_at_start, []}, restart: :temporary}

  def start_held?(),
    do: Application.get_env(:keila, __MODULE__, []) |> Keyword.get(:start_held, false)

  @doc "How many newsletters are affected by releasing now."
  def due_count(%{held: true}), do: Repo.aggregate(due_query(), :count)
  def due_count(_state), do: 0

  @doc "Newsletters that were due during a hold and still wait for a decision."
  @spec missed_campaigns() :: [Campaign.t()]
  def missed_campaigns() do
    state = state()
    Enum.filter(due(), &missed?(&1, state))
  end

  @doc "Whether this newsletter waits for a decision and must not be sent on its own."
  def missed?(%Campaign{sent_at: nil, scheduled_for: %DateTime{} = at} = campaign, state),
    do: state.missed[key(campaign)] == DateTime.to_iso8601(at)

  def missed?(_campaign, _state), do: false

  # The row is locked, so that two changes at once cannot both succeed.
  defp change(fun) do
    Repo.insert!(%SendingState{id: @id}, on_conflict: :nothing)

    {:ok, result} =
      Repo.transaction(fn ->
        from(s in SendingState, where: s.id == @id, lock: "FOR UPDATE")
        |> Repo.one!()
        |> fun.()
      end)

    result
  end

  defp save(state, changes), do: state |> Ecto.Changeset.change(changes) |> Repo.update!()

  defp due(), do: Repo.all(due_query())

  defp due_query() do
    now = DateTime.utc_now()
    from(c in Campaign, where: is_nil(c.sent_at) and c.scheduled_for <= ^now)
  end

  # Returns the newsletters that still wait. Those of an earlier hold stay
  # waiting unless they are sent or skipped now.
  defp settle(:keep_paused, _missed),
    do: Map.new(due(), &{key(&1), DateTime.to_iso8601(&1.scheduled_for)})

  defp settle(:send_missed, _missed), do: %{}

  defp settle(:skip_missed, _missed) do
    due_query()
    |> Repo.update_all(set: [scheduled_for: nil])

    %{}
  end

  defp key(campaign), do: to_string(campaign.id)

  defp notify({:ok, state} = result, what) do
    tell_administrators(Atom.to_string(what), state.set_by)
    result
  end

  defp notify(result, _what), do: result

  @doc false
  # Stored as jobs directly: at the start of the instance the queues do not run yet.
  def tell_administrators(kind, set_by) do
    for user_id <- administrator_ids() do
      Keila.Operations.NoticeWorker.new(%{
        "user_id" => user_id,
        "kind" => kind,
        "set_by" => set_by
      })
      |> Repo.insert!()
    end

    :ok
  end

  @doc false
  def administrator_ids() do
    group = Auth.root_group()

    from(u in Keila.Auth.UserGroup, where: u.group_id == ^group.id, select: u.user_id)
    |> Repo.all()
    |> Enum.filter(&Auth.has_permission?(&1, group.id, "administer_keila"))
  end
end
