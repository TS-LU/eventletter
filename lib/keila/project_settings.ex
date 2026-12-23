defmodule Keila.ProjectSettings do
  @moduledoc """
  Settings of a project that Keila's tables do not hold, such as the language
  and the texts of new emails (ADR 0019).
  """
  use Keila.Repo

  alias Keila.ProjectSettings.Settings

  @doc "Settings of a project, or new empty settings (not saved)."
  @spec get_or_new(Keila.Projects.Project.id()) :: Settings.t()
  def get_or_new(project_id) do
    Repo.get_by(Settings, project_id: project_id) || %Settings{project_id: project_id}
  end

  @doc """
  Saves the settings a new project starts with. Projects from before a setting
  existed are left without it.
  """
  @spec create_for_new_project(Keila.Projects.Project.id()) :: Settings.t()
  def create_for_new_project(project_id) do
    Repo.insert!(%Settings{
      project_id: project_id,
      poll_retention_months: Keila.Polls.Retention.default_months()
    })
  end

  @doc """
  Runs `fun` in a transaction that holds the row of the project, so that a
  change and its log entry are written together and parallel changes read the
  latest values. An error returned by `fun` rolls back.
  """
  @spec locked(Keila.Projects.Project.id(), (-> {:ok, term()} | {:error, term()})) ::
          {:ok, term()} | {:error, term()}
  def locked(project_id, fun) do
    Repo.transaction(fn ->
      from(p in Keila.Projects.Project,
        where: p.id == ^project_id,
        lock: "FOR NO KEY UPDATE",
        select: p.id
      )
      |> Repo.one!()

      case fun.() do
        {:ok, result} -> result
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Validates and saves the settings of a project. A default sender or layout
  must belong to the project.
  """
  @spec update(Keila.Projects.Project.id(), map()) ::
          {:ok, Settings.t()} | {:error, Ecto.Changeset.t()}
  def update(project_id, params) do
    project_id
    |> get_or_new()
    |> Settings.changeset(blank_ids(params))
    |> validate_owned(project_id, :default_sender_id, &Keila.Mailings.get_project_sender/2)
    |> validate_owned(project_id, :default_template_id, &Keila.Templates.get_project_template/2)
    |> Repo.insert_or_update()
  end

  defp blank_ids(params) do
    Map.new(params, fn
      {k, ""} when k in ["default_sender_id", "default_template_id"] -> {k, nil}
      other -> other
    end)
  end

  defp validate_owned(changeset, project_id, field, getter) do
    Ecto.Changeset.validate_change(changeset, field, fn _, id ->
      if is_nil(id) or getter.(project_id, id),
        do: [],
        else: [{field, "does not belong to this project"}]
    end)
  end

  @doc """
  Sender and layout a new campaign starts with when the project has no
  campaign yet. Only the fields that are set.
  """
  @spec campaign_defaults(Keila.Projects.Project.id()) :: map()
  def campaign_defaults(project_id) do
    settings = get_or_new(project_id)

    reject_nil(%{
      sender_id: settings.default_sender_id,
      template_id: settings.default_template_id
    })
  end

  @doc """
  Time zone, language and sender a new event or poll starts with. Only the
  fields that are set; the language of the appointments follows the language
  of the texts when it is not set itself.
  """
  @spec appointment_defaults(Keila.Projects.Project.id()) :: map()
  def appointment_defaults(project_id) do
    settings = get_or_new(project_id)

    reject_nil(%{
      time_zone: settings.time_zone,
      language: settings.appointment_language || settings.language,
      sender_id: settings.default_sender_id
    })
  end

  defp reject_nil(map), do: Map.reject(map, fn {_k, v} -> is_nil(v) end)

  @doc "A changeset for the form."
  @spec change(Settings.t(), map()) :: Ecto.Changeset.t()
  def change(%Settings{} = settings, params \\ %{}), do: Settings.changeset(settings, params)
end
