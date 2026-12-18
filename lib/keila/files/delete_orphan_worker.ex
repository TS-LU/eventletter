defmodule Keila.Files.DeleteOrphanWorker do
  use Oban.Worker, queue: :system

  @impl true
  def perform(%Oban.Job{args: %{"uuid" => uuid}}) do
    case Keila.Files.get_file(uuid) do
      %{project_id: nil} = file ->
        case Keila.Files.delete_file(uuid) do
          {:error, :enoent} ->
            Keila.Repo.delete!(file)
            :ok

          result ->
            result
        end

      _ ->
        :ok
    end
  end
end
