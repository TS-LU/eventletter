defmodule Keila.CampaignGroups do
  @moduledoc """
  Groups of campaigns per project. A group is only a label: deleting a group
  never deletes its campaigns. A campaign can be in several groups. Groups and
  campaigns must belong to the same project.
  """

  import Ecto.Query

  alias Keila.CampaignGroups.Group
  alias Keila.Mailings.Campaign
  alias Keila.Repo

  @members "campaign_group_members"

  @doc "Returns the groups of a project, ordered by position and name."
  @spec list_groups(Keila.Projects.Project.id()) :: [Group.t()]
  def list_groups(project_id) do
    from(g in Group,
      where: g.project_id == ^project_id,
      order_by: [asc: g.position, asc: fragment("lower(?)", g.name)]
    )
    |> Repo.all()
  end

  @doc "Returns the groups of a project with the number of their campaigns."
  @spec list_groups_with_counts(Keila.Projects.Project.id()) :: [{Group.t(), non_neg_integer()}]
  def list_groups_with_counts(project_id) do
    from(g in Group,
      where: g.project_id == ^project_id,
      left_join: m in @members,
      on: m.group_id == g.id,
      group_by: g.id,
      order_by: [asc: g.position, asc: fragment("lower(?)", g.name)],
      select: {g, count(m.campaign_id)}
    )
    |> Repo.all()
  end

  @doc "Returns a group of the project, or `nil`."
  @spec get_project_group(Keila.Projects.Project.id(), Group.id()) :: Group.t() | nil
  def get_project_group(project_id, id) do
    from(g in Group, where: g.id == ^id and g.project_id == ^project_id) |> Repo.one()
  rescue
    Ecto.Query.CastError -> nil
  end

  @spec create_group(Keila.Projects.Project.id(), map()) ::
          {:ok, Group.t()} | {:error, Ecto.Changeset.t()}
  def create_group(project_id, params) do
    %Group{project_id: project_id}
    |> Group.changeset(params)
    |> Repo.insert()
  end

  @spec update_group(Group.t(), map()) :: {:ok, Group.t()} | {:error, Ecto.Changeset.t()}
  def update_group(%Group{} = group, params) do
    group |> Group.changeset(params) |> Repo.update()
  end

  @doc "Deletes a group. Its campaigns stay."
  @spec delete_group(Group.t()) :: :ok
  def delete_group(%Group{} = group) do
    Repo.delete!(group)
    :ok
  end

  @doc "Returns the campaigns of a group, newest first."
  @spec list_campaigns(Group.t()) :: [Campaign.t()]
  def list_campaigns(%Group{} = group) do
    from(c in Campaign,
      join: m in @members,
      on: m.campaign_id == c.id,
      join: g in Group,
      on: g.id == m.group_id,
      where: g.id == ^group.id and c.project_id == g.project_id,
      order_by: [desc_nulls_first: c.sent_at, desc: c.updated_at]
    )
    |> Repo.all()
  end

  @doc "Returns the IDs of the campaigns in a group."
  @spec campaign_ids(Group.t()) :: [Campaign.id()]
  def campaign_ids(%Group{} = group) do
    group |> list_campaigns() |> Enum.map(& &1.id)
  end

  @doc """
  Returns a map from campaign ID to the groups of each campaign, for the
  given campaigns.
  """
  @spec groups_by_campaign([Campaign.t()]) :: %{Campaign.id() => [Group.t()]}
  def groups_by_campaign([]), do: %{}

  def groups_by_campaign(campaigns) do
    ids = Enum.map(campaigns, & &1.id)

    from(g in Group,
      join: m in @members,
      on: m.group_id == g.id,
      join: c in Campaign,
      on: c.id == m.campaign_id and c.project_id == g.project_id,
      where: c.id in ^ids,
      order_by: [asc: g.position, asc: fragment("lower(?)", g.name)],
      select: {c.id, g}
    )
    |> Repo.all()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
  end

  @doc """
  Sets the campaigns of a group. Campaigns of other projects are ignored.
  Returns the number of campaigns in the group.
  """
  @spec set_campaigns(Group.t(), [Campaign.id()]) :: {:ok, non_neg_integer()}
  def set_campaigns(%Group{} = group, campaign_ids) do
    campaign_ids = project_campaign_ids(group.project_id, campaign_ids)
    group_id = raw_group_id(group)

    Repo.transaction(fn ->
      from(m in @members, where: m.group_id == ^group_id) |> Repo.delete_all()

      rows = Enum.map(campaign_ids, &%{group_id: group_id, campaign_id: &1})
      Repo.insert_all(@members, rows, on_conflict: :nothing)
      length(rows)
    end)
  end

  @doc """
  Adds or removes one campaign of the project to or from a group.
  """
  @spec put_campaign(Group.t(), Campaign.id(), boolean()) :: :ok | {:error, :not_found}
  def put_campaign(%Group{} = group, campaign_id, member?) do
    case project_campaign_ids(group.project_id, [campaign_id]) do
      [raw_campaign_id] ->
        group_id = raw_group_id(group)

        if member?,
          do:
            Repo.insert_all(@members, [%{group_id: group_id, campaign_id: raw_campaign_id}],
              on_conflict: :nothing
            ),
          else:
            from(m in @members,
              where: m.group_id == ^group_id and m.campaign_id == ^raw_campaign_id
            )
            |> Repo.delete_all()

        :ok

      [] ->
        {:error, :not_found}
    end
  end

  # Raw integer IDs of the given campaigns that belong to the project.
  defp project_campaign_ids(_project_id, []), do: []

  defp project_campaign_ids(project_id, campaign_ids) do
    campaign_ids =
      Enum.flat_map(campaign_ids, fn id ->
        case Ecto.Type.cast(Campaign.Id, id) do
          {:ok, id} -> if match?({:ok, _}, Campaign.Id.dump(id)), do: [id], else: []
          _ -> []
        end
      end)

    from(c in Campaign,
      where: c.project_id == ^project_id and c.id in ^campaign_ids,
      select: type(c.id, :integer)
    )
    |> Repo.all()
  end

  defp raw_group_id(%Group{id: id}) do
    {:ok, raw} = Group.Id.dump(id)
    raw
  end
end
