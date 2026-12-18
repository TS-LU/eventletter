defmodule Keila.Instance.UpdateCronWorker do
  use Oban.Worker,
    queue: :system,
    unique: [
      period: :infinity,
      states: [:available, :scheduled, :executing]
    ]

  use Keila.Repo
  alias Keila.Instance

  @impl true
  def perform(_job) do
    if Instance.update_checks_enabled?() do
      case Instance.fetch_updates() do
        :error ->
          {:cancel, :update_check_unavailable}

        releases ->
          Instance.get_instance()
          |> change()
          |> put_embed(:available_updates, releases)
          |> Repo.update()
      end
    else
      :ok
    end
  end
end
