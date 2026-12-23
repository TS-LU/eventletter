defmodule Keila.Polls.CalendarLimit do
  @moduledoc """
  How often calendars are fetched (ADR 0038): a few times per person and per
  minute for the whole instance, and one fetch at a time per person and per
  network.

  The counters are only in memory. An attempt is forgotten as soon as its
  window has passed, and a network is only kept while its fetch runs. The page
  says so to the people whose attempts are counted.

  `config :keila, Keila.Polls.CalendarLimit` takes `:person` and `:instance` as
  `{attempts, milliseconds}`.
  """
  use GenServer

  @limits [person: {5, :timer.minutes(15)}, instance: {60, :timer.minutes(1)}]

  def start_link(opts) do
    {name, opts} = Keyword.pop(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  @doc "Milliseconds for which an attempt of a person counts."
  @spec person_window() :: pos_integer()
  def person_window, do: limits([]) |> Keyword.fetch!(:person) |> elem(1)

  @doc """
  Runs `fun` if `person` and `network` are within the limits, and returns
  `{:error, :busy}` otherwise. `network` is `nil` when the address of the
  visitor is unknown.
  """
  @spec run(term(), String.t() | nil, (-> result), GenServer.server()) ::
          result | {:error, :busy}
        when result: term()
  def run(person, network, fun, server \\ __MODULE__) do
    case GenServer.call(server, {:take, person, network}) do
      {:ok, ref} ->
        try do
          fun.()
        after
          GenServer.call(server, {:done, ref})
        end

      :busy ->
        {:error, :busy}
    end
  end

  @impl true
  def init(opts), do: {:ok, %{limits: limits(opts), counts: %{}, running: %{}}}

  @impl true
  def handle_call({:take, person, network}, {caller, _}, state) do
    person = {:person, person}
    taken = [person] ++ if(network, do: [{:network, network}], else: [])

    if running?(state, taken) or full?(state, person, :person) or
         full?(state, :instance, :instance) do
      {:reply, :busy, state}
    else
      # A caller that is killed gives its place back as well.
      ref = Process.monitor(caller)
      state = state |> count(person, :person) |> count(:instance, :instance)
      {:reply, {:ok, ref}, put_in(state.running[ref], taken)}
    end
  end

  def handle_call({:done, ref}, _from, state) do
    Process.demonitor(ref, [:flush])
    {:reply, :ok, %{state | running: Map.delete(state.running, ref)}}
  end

  @impl true
  def handle_info({:forget, key}, state) do
    counts =
      case state.counts do
        %{^key => 1} -> Map.delete(state.counts, key)
        %{^key => count} -> Map.put(state.counts, key, count - 1)
        counts -> counts
      end

    {:noreply, %{state | counts: counts}}
  end

  def handle_info({:DOWN, ref, :process, _, _}, state),
    do: {:noreply, %{state | running: Map.delete(state.running, ref)}}

  defp limits(opts) do
    @limits
    |> Keyword.merge(Application.get_env(:keila, __MODULE__, []))
    |> Keyword.merge(opts)
  end

  defp running?(state, taken),
    do: Enum.any?(state.running, fn {_ref, keys} -> Enum.any?(taken, &(&1 in keys)) end)

  defp full?(state, key, limit) do
    {attempts, _window} = Keyword.fetch!(state.limits, limit)
    Map.get(state.counts, key, 0) >= attempts
  end

  defp count(state, key, limit) do
    {_attempts, window} = Keyword.fetch!(state.limits, limit)
    Process.send_after(self(), {:forget, key}, window)
    %{state | counts: Map.update(state.counts, key, 1, &(&1 + 1))}
  end
end
