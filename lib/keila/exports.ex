defmodule Keila.Exports do
  @moduledoc """
  What a project may export, and the log of it (ADR 0025).

  The instance sets the loosest level with the variable `EXPORTS`, a project
  can only be stricter:

  - `:off`: no exports
  - `:summary`: numbers, contents and history, no lists of people (default)
  - `:full`: lists of recipients and participants as well

  The contact export of Keila is not part of this.
  """
  use Keila.Repo

  alias Keila.Exports.LogEntry
  alias Keila.ProjectSettings

  @levels [:off, :summary, :full]
  @purposes ~w(proof accounting attendance)

  @type level :: :off | :summary | :full

  @doc "All levels, the strictest first."
  @spec levels() :: [level()]
  def levels, do: @levels

  @doc "Purposes a list with personal data can be exported for."
  @spec purposes() :: [String.t()]
  def purposes, do: @purposes

  @doc "The loosest level this instance allows."
  @spec instance_level() :: level()
  def instance_level do
    :keila
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:level)
    |> parse(:summary)
  end

  @doc "The level that applies to a project."
  @spec level(Keila.Projects.Project.id()) :: level()
  def level(project_id),
    do: effective(ProjectSettings.get_or_new(project_id).export_level)

  @doc "The level a project setting leads to on this instance."
  @spec effective(String.t() | nil) :: level()
  def effective(setting) do
    instance = instance_level()
    Enum.min_by([instance, parse(setting, instance)], &rank/1)
  end

  @doc "True when lists with personal data may be exported."
  @spec lists?(Keila.Projects.Project.id()) :: boolean()
  def lists?(project_id), do: level(project_id) == :full

  @doc "True when `new` allows more than `old`."
  @spec looser?(level(), level()) :: boolean()
  def looser?(new, old), do: rank(new) > rank(old)

  @doc "Writes down an export of a list with personal data."
  @spec log_export(Keila.Projects.Project.id(), map(), map()) :: :ok
  def log_export(project_id, user, attrs),
    do: log(project_id, user, Map.put(attrs, :action, "export"))

  @doc "Writes down a change of the level of exports."
  @spec log_level(Keila.Projects.Project.id(), map(), level(), level()) :: :ok
  def log_level(project_id, user, old, new) do
    log(project_id, user, %{
      action: "level",
      old_level: to_string(old),
      new_level: to_string(new)
    })
  end

  @doc "The latest entries of the log of a project, newest first."
  @spec list_log(Keila.Projects.Project.id(), pos_integer()) :: [LogEntry.t()]
  def list_log(project_id, limit \\ 50) do
    from(e in LogEntry,
      where: e.project_id == ^project_id,
      order_by: [desc: e.inserted_at, desc: e.id],
      limit: ^limit
    )
    |> Repo.all()
  end

  defp log(project_id, user, attrs) do
    %LogEntry{project_id: project_id, user_id: user.id, user_email: user.email}
    |> struct!(attrs)
    |> Repo.insert!()

    :ok
  end

  defp parse("off", _default), do: :off
  defp parse("summary", _default), do: :summary
  defp parse("full", _default), do: :full
  # A value nobody knows never opens anything.
  defp parse(value, default) when value in [nil, ""], do: default
  defp parse(_unknown, _default), do: :off

  defp rank(:off), do: 0
  defp rank(:summary), do: 1
  defp rank(:full), do: 2
end
