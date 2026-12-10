defmodule KeilaWeb.PollsEnabledPlug do
  @moduledoc """
  Answers every poll page with "not found" while date polls are switched off
  (`Keila.Polls.enabled?/0`).
  """
  @behaviour Plug

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    if Keila.Polls.enabled?(), do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
