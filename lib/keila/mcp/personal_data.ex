defmodule Keila.Mcp.PersonalData do
  @moduledoc """
  Whether AI assistants get names and answers of people (ADR 0043).

  They do only if all of this holds, checked at every request:

    * the operator allows it (`MCP_PERSONAL_DATA`),
    * no project of the instance names a purpose that makes a participation a
      special category of data (Art. 9 GDPR), and every project has answered
      that question,
    * a responsible member has switched it on for the project, and
    * the assistant was connected after that, so that the person who connected
      it was told.
  """
  use Keila.Repo

  alias Keila.{Mcp, Privacy, ProjectSettings}
  alias Keila.Auth.User
  alias Keila.Mcp.Retrieval
  alias Keila.Projects.Project
  alias Keila.ProjectSettings.Settings

  @confirmations ~w(business_account privacy_notice no_special_data)
  @keep_days 365

  @doc "What has to be confirmed to switch it on."
  @spec confirmations() :: [String.t()]
  def confirmations, do: @confirmations

  @doc "Whether the operator allows it."
  @spec enabled?() :: boolean()
  def enabled?, do: Mcp.enabled?() and Mcp.personal_data?()

  @doc """
  Whether a project of the instance has a special purpose or has not answered
  the question about it. The purpose describes the organisation, so a neutral
  project next to it would still tell who is close to the organisation.
  """
  @spec locked?() :: boolean()
  def locked? do
    from(p in Project,
      left_join: s in Settings,
      on: s.project_id == p.id,
      where:
        is_nil(s.purpose_set_at) or is_nil(s.organisation_purposes) or
          s.organisation_purposes != ^[]
    )
    |> Repo.exists?()
  end

  @doc "Whether a project has it switched on, even if it is locked right now."
  @spec switched_on?(Settings.t() | Project.id()) :: boolean()
  def switched_on?(%Settings{assistant_personal_since: since}), do: not is_nil(since)

  def switched_on?(project_id),
    do: project_id |> ProjectSettings.get_or_new() |> switched_on?()

  @doc "Whether an assistant connected at this time gets names and answers of a project now."
  @spec allowed?(Project.id(), DateTime.t()) :: boolean()
  def allowed?(project_id, connected_at) do
    enabled?() and connected_after?(ProjectSettings.get_or_new(project_id), connected_at) and
      not locked?()
  end

  defp connected_after?(%Settings{assistant_personal_since: nil}, _connected_at), do: false

  defp connected_after?(%Settings{assistant_personal_since: since}, connected_at),
    do: DateTime.after?(connected_at, since)

  @doc """
  Switches it on. `params` holds the name of the provider and one `"true"` for
  each of `confirmations/0`.
  """
  @spec switch_on(Project.id(), map(), User.t()) ::
          {:ok, Settings.t()} | {:error, :unavailable | :unconfirmed | Ecto.Changeset.t()}
  def switch_on(project_id, params, user) do
    ProjectSettings.locked(project_id, fn ->
      cond do
        not enabled?() or locked?() -> {:error, :unavailable}
        Enum.any?(@confirmations, &(params[&1] != "true")) -> {:error, :unconfirmed}
        true -> save(project_id, params["provider"], DateTime.utc_now(:second), user)
      end
    end)
  end

  @doc "Switches it off, at once for all assistants."
  @spec switch_off(Project.id(), User.t()) :: {:ok, Settings.t()}
  def switch_off(project_id, user),
    do: ProjectSettings.locked(project_id, fn -> save(project_id, nil, nil, user) end)

  defp save(project_id, provider, since, user) do
    old = ProjectSettings.get_or_new(project_id)

    with {:ok, new} <-
           old |> Settings.assistant_changeset(provider, since) |> Repo.insert_or_update() do
      if old.assistant_provider != new.assistant_provider,
        do:
          Privacy.log(
            project_id,
            user,
            "assistant",
            old.assistant_provider,
            new.assistant_provider
          )

      {:ok, new}
    end
  end

  @doc "Writes down that an assistant got the names of `people` persons."
  @spec record(Project.id(), User.id(), String.t(), String.t(), non_neg_integer()) :: :ok
  def record(project_id, user_id, access, tool, people) do
    Repo.insert!(%Retrieval{
      project_id: project_id,
      user_id: user_id,
      access: access,
      tool: tool,
      people: people
    })

    :ok
  end

  @doc "The latest retrievals of a project, newest first."
  @spec list_retrievals(Project.id(), pos_integer()) :: [Retrieval.t()]
  def list_retrievals(project_id, limit \\ 50) do
    from(r in Retrieval,
      where: r.project_id == ^project_id,
      order_by: [desc: r.inserted_at, desc: r.id],
      limit: ^limit,
      preload: :user
    )
    |> Repo.all()
  end

  @doc "Removes retrievals older than a year."
  @spec purge() :: :ok
  def purge do
    before = DateTime.add(DateTime.utc_now(:second), -@keep_days, :day)
    Repo.delete_all(from(r in Retrieval, where: r.inserted_at < ^before))
    :ok
  end
end
