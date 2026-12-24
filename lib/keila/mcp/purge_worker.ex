defmodule Keila.Mcp.PurgeWorker do
  @moduledoc "Removes ended connections of AI assistants, expired tokens and old retrievals."

  use Oban.Worker, queue: :system, max_attempts: 1

  @impl true
  def perform(_job) do
    Keila.Mcp.Connections.purge()
    Keila.Mcp.PersonalData.purge()
    :ok
  end
end
