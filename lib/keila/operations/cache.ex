defmodule Keila.Operations.Cache do
  @moduledoc """
  Keeps the result of an expensive read for a short time.

  The value is computed inside the process, so many requests at once lead to one
  computation. There is one process per kind, so that a slow read of one kind
  does not hold up the others.
  """

  use GenServer

  def child_spec(name),
    do: %{id: {__MODULE__, name}, start: {__MODULE__, :start_link, [name]}}

  def start_link(name), do: GenServer.start_link(__MODULE__, nil, name: name)

  @doc """
  The value of `key`, at most `ttl` milliseconds old. `fun` gets `timeout`
  milliseconds; after that, and when it fails, `:error` is returned and nothing
  is kept.

  With `on_error: value` a failure is answered with `value`, which is kept like
  any other, so that the next requests do not run the failing read again.
  """
  @spec fetch(atom(), term(), non_neg_integer(), pos_integer(), (-> term()), keyword()) ::
          {:ok, term()} | :error
  def fetch(name, key, ttl, timeout, fun, opts \\ []) do
    GenServer.call(name, {:fetch, key, ttl, timeout, fun, opts}, timeout * 2 + 1000)
  catch
    :exit, _ -> :error
  end

  @doc "Forgets the values of one kind."
  def clear(name), do: GenServer.call(name, :clear)

  @impl true
  def init(nil), do: {:ok, %{}}

  @impl true
  def handle_call({:fetch, key, ttl, timeout, fun, opts}, _from, values) do
    now = System.monotonic_time(:millisecond)

    case values do
      %{^key => {value, at}} when now - at < ttl ->
        {:reply, {:ok, value}, values}

      _ ->
        case run(fun, timeout) |> fallback(opts) do
          {:ok, value} ->
            at = System.monotonic_time(:millisecond)
            {:reply, {:ok, value}, Map.put(values, key, {value, at})}

          :error ->
            {:reply, :error, Map.delete(values, key)}
        end
    end
  end

  def handle_call(:clear, _from, _values), do: {:reply, :ok, %{}}

  defp fallback(:error, on_error: value), do: {:ok, value}
  defp fallback(result, _opts), do: result

  defp run(fun, timeout) do
    task = Task.Supervisor.async_nolink(Keila.TaskSupervisor, fun)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, value} -> {:ok, value}
      _ -> :error
    end
  end
end
