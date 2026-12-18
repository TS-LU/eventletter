defmodule Keila.Operations.Maintenance do
  @moduledoc """
  The maintenance mode of the instance (ADR 0036).

  While it is on, visitors and the project API get a maintenance page, nothing
  is sent and the job queues rest, except the one of the system emails. So the
  database is quiet once no job is running any more, and can be backed up or
  copied without stopping the application. Administrators of the instance can
  still sign in and end it.
  """

  import Ecto.Query
  alias Keila.Operations.{MaintenanceState, Sending}
  alias Keila.Repo

  @id 1
  # Every queue but `system_mailer`: sign-in and notices must keep working. The
  # notification workers of events and polls run there and wait while the
  # state is on.
  @resting [:mailer, :campaign_renderer, :campaign_scheduler, :system]

  def resting_queues(), do: @resting

  @doc "The current state. Without a stored state the instance is open."
  @spec state() :: MaintenanceState.t()
  def state(), do: Repo.get(MaintenanceState, @id) || %MaintenanceState{id: @id}

  def enabled?(), do: Repo.exists?(from s in MaintenanceState, where: s.id == @id and s.enabled)

  @doc "The state as the instance interface shows it."
  def view(%MaintenanceState{} = state \\ state()) do
    %{
      enabled: state.enabled,
      message: state.message,
      retry_after_seconds: state.retry_after_seconds,
      since: state.since,
      set_by: state.set_by
    }
  end

  @doc "Switches it on. Switching on what is on changes nothing."
  @spec enable(String.t() | nil, pos_integer(), String.t()) ::
          {:ok | :unchanged, MaintenanceState.t()}
  def enable(message, retry_after_seconds, set_by) do
    serialized(fn -> do_enable(message, retry_after_seconds, set_by) end)
  end

  defp do_enable(message, retry_after_seconds, set_by) do
    result =
      change(fn
        %{enabled: true} = state ->
          {:unchanged, state}

        state ->
          {:ok,
           save(state, %{
             enabled: true,
             message: message && String.slice(message, 0, 200),
             retry_after_seconds: retry_after_seconds,
             since: DateTime.utc_now(:second),
             set_by: set_by
           })}
      end)

    with {:ok, state} <- result do
      Enum.each(@resting, &Oban.pause_queue(queue: &1))
      KeilaWeb.LiveAuth.recheck_all()
      Sending.tell_administrators("maintenance_on", state.set_by)
    end

    result
  end

  @doc """
  Switches it off. Newsletters that were due meanwhile are not sent on their
  own, as after held sending.
  """
  @spec disable() :: {:ok | :unchanged, MaintenanceState.t()}
  def disable(), do: serialized(&do_disable/0)

  defp do_disable() do
    result =
      change(fn
        %{enabled: false} = state ->
          {:unchanged, state}

        state ->
          # Before the state changes, so that no run of the schedule comes first.
          Sending.keep_due_waiting()

          {:ok, save(state, %{enabled: false, message: nil, since: nil, set_by: nil})}
      end)

    with {:ok, state} <- result do
      Enum.each(@resting, &Oban.resume_queue(queue: &1))
      Sending.tell_administrators("maintenance_off", state.set_by)
    end

    result
  end

  @doc "The queues as they are started: resting while maintenance is on."
  def queues(queues) do
    if enabled?() do
      Enum.map(queues, fn {name, limit} ->
        if name in @resting, do: {name, [limit: limit, paused: true]}, else: {name, limit}
      end)
    else
      queues
    end
  end

  # One application node. Keep the queue signals ordered with the commits.
  defp serialized(fun), do: :global.trans({__MODULE__, self()}, fun, [node()])

  # The row is locked, so that two changes at once cannot both succeed.
  defp change(fun) do
    Repo.insert!(%MaintenanceState{id: @id}, on_conflict: :nothing)

    {:ok, result} =
      Repo.transaction(fn ->
        from(s in MaintenanceState, where: s.id == @id, lock: "FOR UPDATE")
        |> Repo.one!()
        |> fun.()
      end)

    result
  end

  defp save(state, changes), do: state |> Ecto.Changeset.change(changes) |> Repo.update!()
end
