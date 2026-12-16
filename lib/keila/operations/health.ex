defmodule Keila.Operations.Health do
  @moduledoc """
  Whether the instance can do its work: the database answers, every migration
  has run and the job queue is up (ADR 0036).
  """

  alias Keila.Operations.Cache
  alias Keila.Repo

  @cache Keila.Operations.HealthCache

  @doc "`HEALTH_ENDPOINTS`: `:all`, `:live` or `:off`."
  def endpoints(),
    do: Application.get_env(:keila, __MODULE__, []) |> Keyword.get(:endpoints, :all)

  @doc "The answer is kept for two seconds, also when the check fails."
  @spec ready?() :: boolean()
  def ready?() do
    Cache.fetch(@cache, :ready, 2000, 1500, &check/0, on_error: false) == {:ok, true}
  end

  @doc "Applied and expected number of migrations."
  @spec migrations() :: %{applied: integer(), expected: integer(), pending: integer()}
  def migrations() do
    expected = expected_versions()

    %{rows: rows} = Repo.query!("SELECT version FROM schema_migrations", [], timeout: 1000)
    applied = MapSet.new(rows, fn [version] -> version end)

    %{
      applied: MapSet.size(applied),
      expected: MapSet.size(expected),
      pending: MapSet.size(MapSet.difference(expected, applied))
    }
  end

  defp check() do
    migrations().pending == 0 and Oban.Registry.whereis(Oban) != nil
  end

  defp expected_versions() do
    Ecto.Migrator.migrations_path(Repo)
    |> Path.join("*.exs")
    |> Path.wildcard()
    |> MapSet.new(fn path ->
      {version, _} = path |> Path.basename() |> Integer.parse()
      version
    end)
  end
end
