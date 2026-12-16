defmodule Keila.ReleaseTasks do
  @moduledoc """
  One-off commands you can run on Keila releases.

  Run the functions from this module like this:
  `bin/keila eval "Keila.ReleaseTasks.init()"`

  If you’re using the official Docker image, run them like this:
  `docker run pentacent/keila eval "Keila.ReleaseTasks.init()"`
  """

  @doc """
  Initializes the database and inserts fixtues.
  """
  def init() do
    migrate()

    Ecto.Migrator.with_repo(Keila.Repo, fn _ ->
      Code.eval_file(Path.join(:code.priv_dir(:keila), "repo/seeds.exs"))
      {:ok, :stop}
    end)
  end

  @doc """
  Eventletter: creates a key of the instance (ADR 0036) and prints it once.
  Nothing else is printed to standard output, and the key is written nowhere.

      bin/keila eval 'Keila.ReleaseTasks.create_instance_key("monitoring", ["status"], 90)'
  """
  def create_instance_key(name, rights \\ ["status"], days \\ 90) do
    {:ok, _, _} =
      Ecto.Migrator.with_repo(Keila.Repo, fn _ ->
        case Keila.InstanceKeys.create(%{name: name, rights: rights, days: days}) do
          {:ok, token} -> IO.puts(token.key)
          {:error, field} -> raise ArgumentError, "Invalid #{field}"
        end
      end)

    :ok
  end

  @doc """
  Runs database migrations.
  """
  def migrate do
    {:ok, _, _} = Ecto.Migrator.with_repo(Keila.Repo, &Ecto.Migrator.run(&1, :up, all: true))
  end

  @doc """
  Rolls back database migrations to given version.
  """
  def rollback(version) do
    {:ok, _, _} = Ecto.Migrator.with_repo(Keila.Repo, &Ecto.Migrator.run(&1, :down, to: version))
  end
end
