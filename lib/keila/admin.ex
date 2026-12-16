defmodule Keila.Admin do
  @moduledoc """
  Context for manual admin and maintenance tasks.

  TODO It’s worth considering evolving this module into one for managing
  account-related data that should not necessarily be part of the Auth context.
  """

  use Keila.Repo
  alias Keila.Accounts
  alias Keila.Auth
  alias Keila.Auth.{User, Group, UserGroup}

  @doc """
  Deletes a user from the database including all data from projects which belong
  to this user only.

  Eventletter: returns `{:error, :shared_project}` and deletes nothing when the
  account of the user ends with this deletion and a project below it still has
  a member of another account. Such a project would be deleted with the account.
  """
  @spec purge_user(User.id()) :: :ok | {:error, :shared_project}
  def purge_user(id) do
    case Repo.transaction(fn -> do_purge_user(id) end) do
      {:ok, :ok} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp do_purge_user(id) do
    user = Repo.get!(User, id)

    account = Accounts.get_user_account(id)
    Repo.one!(from(g in Group, where: g.id == ^account.group_id, lock: "FOR UPDATE"))
    account_empty? = Accounts.list_account_users(account.id) |> Enum.count() == 1

    if account_empty? and shared_project?(account, id), do: Repo.rollback(:shared_project)

    user_groups = Auth.list_user_groups(user.id)
    user_group_ids = Enum.map(user_groups, & &1.id)
    root_group = Auth.root_group()

    :ok = Auth.delete_user(id)

    if account_empty?, do: Repo.delete(account)

    empty_user_groups =
      from(ug in UserGroup,
        where: ug.group_id in ^user_group_ids,
        distinct: ug.group_id,
        select: ug.group_id
      )

    from(g in Group,
      where:
        g.id in ^user_group_ids and g.id != ^root_group.id and
          g.id not in subquery(empty_user_groups)
    )
    |> Repo.delete_all()

    :ok
  end

  # Removing the account group also removes the project groups below it. A
  # project is shared when somebody other than the user is a member of it.
  defp shared_project?(account, user_id) do
    project_group_ids =
      from(g in Group,
        where: g.parent_id == ^account.group_id,
        order_by: g.id,
        select: g.id,
        lock: "FOR UPDATE"
      )
      |> Repo.all()

    Repo.exists?(
      from(ug in UserGroup, where: ug.group_id in ^project_group_ids and ug.user_id != ^user_id)
    )
  end
end
