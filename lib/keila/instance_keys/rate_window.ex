defmodule Keila.InstanceKeys.RateWindow do
  @moduledoc """
  Counts events per key in a fixed window, in memory.

  The counts are lost at a restart and are kept per node, which is enough for
  one application container.
  """

  use GenServer

  @table __MODULE__
  @sweep_ms :timer.minutes(10)

  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @doc "Counts one event and returns the number in the current window."
  @spec hit(term(), pos_integer()) :: pos_integer()
  def hit(key, window_seconds) do
    {slot, ends_at} = slot(window_seconds)
    :ets.update_counter(@table, {key, slot}, {2, 1}, {{key, slot}, 0, ends_at})
  end

  @doc "The number of events in the current window."
  @spec count(term(), pos_integer()) :: non_neg_integer()
  def count(key, window_seconds) do
    {slot, _} = slot(window_seconds)

    case :ets.lookup(@table, {key, slot}) do
      [{_, count, _}] -> count
      [] -> 0
    end
  end

  @doc "Seconds until the current window ends."
  @spec retry_after(pos_integer()) :: pos_integer()
  def retry_after(window_seconds) do
    {_, ends_at} = slot(window_seconds)
    max(ends_at - now(), 1)
  end

  @doc "Forgets all counts (for tests)."
  def reset(), do: :ets.delete_all_objects(@table)

  @impl true
  def init(nil) do
    :ets.new(@table, [:named_table, :public, :set, write_concurrency: true])
    Process.send_after(self(), :sweep, @sweep_ms)
    {:ok, nil}
  end

  @impl true
  def handle_info(:sweep, state) do
    now = now()
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:<, :"$1", now}], [true]}])
    Process.send_after(self(), :sweep, @sweep_ms)
    {:noreply, state}
  end

  defp slot(window_seconds) do
    slot = div(now(), window_seconds)
    {slot, (slot + 1) * window_seconds}
  end

  defp now(), do: System.system_time(:second)
end
