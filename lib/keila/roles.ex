defmodule Keila.Roles do
  @moduledoc """
  Roles of the members of a project (ADR 0028).

  | Role | May |
  |---|---|
  | `:responsible` | everything, also sending |
  | `:editor` | prepare drafts, preview and send test emails; look at contacts |
  | `:helper` | see participant lists and replies and record attendance |
  | `:reader` | see numbers, sent emails and the archive |

  A member without a stored role is responsible, so nothing changes for
  existing projects. A project always keeps at least one responsible member.
  """
  use Keila.Repo
  alias Keila.Auth
  alias Keila.Projects.Project
  alias Keila.Roles.ProjectRole

  @type role :: :responsible | :editor | :helper | :reader
  @type permission :: :view | :participants | :contacts | :edit | :manage

  @roles [:responsible, :editor, :helper, :reader]

  @permissions %{
    responsible: [:view, :participants, :contacts, :edit, :manage],
    editor: [:view, :participants, :contacts, :edit],
    helper: [:view, :participants],
    reader: [:view]
  }

  @doc "All roles, the one with the most rights first."
  @spec roles() :: [role()]
  def roles, do: @roles

  @doc "The role of a member."
  @spec role(Project.id(), Keila.Auth.User.id()) :: role()
  def role(project_id, user_id) do
    from(r in ProjectRole,
      where: r.project_id == ^project_id and r.user_id == ^user_id,
      select: r.role
    )
    |> Repo.one() || :responsible
  end

  @doc "Whether a role includes a permission. Anything unknown is refused."
  @spec allows?(role() | nil, permission()) :: boolean()
  def allows?(role, permission), do: permission in Map.get(@permissions, role, [])

  @doc "The members of a project with their roles, sorted by email address."
  @spec members(Project.t()) :: [%{user: Keila.Auth.User.t(), role: role()}]
  def members(%Project{} = project) do
    stored =
      from(r in ProjectRole, where: r.project_id == ^project.id, select: {r.user_id, r.role})
      |> Repo.all()
      |> Map.new()

    project.group_id
    |> Auth.list_group_users()
    |> Enum.map(&%{user: &1, role: Map.get(stored, &1.id, :responsible)})
    |> Enum.sort_by(&String.downcase(&1.user.email))
  end

  @doc "Makes the user with this email address a member of the project."
  @spec add_member(Project.t(), String.t(), role()) ::
          :ok | {:error, :unknown_user | :already_member}
  def add_member(%Project{} = project, email, role) when role in @roles do
    case Auth.find_user_by_email(String.trim(email || "")) do
      nil ->
        {:error, :unknown_user}

      user ->
        locked(project, fn ->
          if Auth.user_in_group?(user.id, project.group_id) do
            {:error, :already_member}
          else
            :ok = Auth.add_user_to_group(user.id, project.group_id)
            store(project.id, user.id, role)
          end
        end)
    end
  end

  @doc "Changes the role of a member."
  @spec set_role(Project.t(), Keila.Auth.User.id(), role()) ::
          :ok | {:error, :not_a_member | :last_responsible}
  def set_role(%Project{} = project, user_id, role) when role in @roles do
    locked(project, fn ->
      with :ok <- ensure_member(project, user_id),
           :ok <- ensure_responsible_stays(project, user_id, role) do
        store(project.id, user_id, role)
      end
    end)
  end

  @doc "Removes a member from the project. The account of the user stays."
  @spec remove_member(Project.t(), Keila.Auth.User.id()) ::
          :ok | {:error, :not_a_member | :last_responsible}
  def remove_member(%Project{} = project, user_id) do
    locked(project, fn ->
      with :ok <- ensure_member(project, user_id),
           :ok <- ensure_responsible_stays(project, user_id, nil) do
        :ok = Auth.remove_user_from_group(user_id, project.group_id)
        delete(project.id, user_id)
      end
    end)
  end

  # Changes of one project are made one after the other, so that two of them
  # cannot take away the last responsible member together.
  defp locked(project, fun) do
    {:ok, result} =
      Repo.transaction(fn ->
        from(p in Project, where: p.id == ^project.id, select: p.id, lock: "FOR UPDATE")
        |> Repo.one()

        fun.()
      end)

    result
  end

  defp ensure_member(project, user_id) do
    if Auth.user_in_group?(user_id, project.group_id), do: :ok, else: {:error, :not_a_member}
  end

  defp ensure_responsible_stays(_project, _user_id, :responsible), do: :ok

  defp ensure_responsible_stays(project, user_id, _new_role) do
    if Enum.any?(members(project), &(&1.role == :responsible and &1.user.id != user_id)),
      do: :ok,
      else: {:error, :last_responsible}
  end

  defp store(project_id, user_id, :responsible), do: delete(project_id, user_id)

  defp store(project_id, user_id, role) do
    Repo.insert!(%ProjectRole{project_id: project_id, user_id: user_id, role: role},
      on_conflict: {:replace, [:role, :updated_at]},
      conflict_target: [:project_id, :user_id]
    )

    :ok
  end

  defp delete(project_id, user_id) do
    from(r in ProjectRole, where: r.project_id == ^project_id and r.user_id == ^user_id)
    |> Repo.delete_all()

    :ok
  end
end
