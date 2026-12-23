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
  Eventletter: deletes the answers and addresses of open polls that are past
  their time, as the hourly job does. Run it after a backup was restored, before
  the application starts. It raises when something could not be deleted.

      bin/keila eval 'Keila.ReleaseTasks.purge_open_polls()'
  """
  def purge_open_polls do
    now = DateTime.utc_now()

    {:ok, left, _} =
      Ecto.Migrator.with_repo(Keila.Repo, fn _ ->
        Keila.Polls.Open.purge(now)
        Keila.Polls.Open.due_count(now)
      end)

    if left > 0 do
      raise "Not done. Open polls that still keep answers or addresses past their time: " <>
              "#{left}. The errors above say why. Do not start the application."
    end

    IO.puts("Open polls: nothing past its time is left")
  end

  @doc """
  Eventletter: repeats the deletion of answers of an open poll after a backup was
  restored. The log names them, as in "Answer npor_… of the open poll npll_…
  deleted". Pass `:all` for "All 3 answers of the open poll npll_… deleted".

      bin/keila eval 'Keila.ReleaseTasks.delete_open_answers("npll_…", ["npor_…"])'
  """
  def delete_open_answers(poll_id, answers) do
    {:ok, _, _} =
      Ecto.Migrator.with_repo(Keila.Repo, fn _ ->
        poll = Keila.Polls.get_poll(poll_id) || raise ArgumentError, "No poll #{poll_id}"
        delete_answers(poll, answers)
      end)

    :ok
  end

  defp delete_answers(poll, :all) do
    {:ok, count} = Keila.Polls.Open.delete_all_responses(poll)
    IO.puts("#{count} answers deleted")
  end

  defp delete_answers(poll, ids) when is_list(ids) do
    for id <- ids do
      case Keila.Polls.Open.delete_response(poll, id) do
        :ok -> IO.puts("#{id}: deleted")
        {:error, :not_found} -> IO.puts("#{id}: not stored")
      end
    end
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
