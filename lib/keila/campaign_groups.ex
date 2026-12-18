defmodule Keila.CampaignGroups do
  @moduledoc """
  Groups of campaigns, events and date polls per project (ADR 0016, ADR 0023).
  A group is only a label: deleting a group never deletes what is in it. An
  item can be in several groups. Groups and their items must belong to the same
  project.
  """

  import Ecto.Query

  alias Keila.CampaignGroups.Group
  alias Keila.Events.Event
  alias Keila.Mailings.Campaign
  alias Keila.Polls.Poll
  alias Keila.Repo

  @members "campaign_group_members"
  @event_members "campaign_group_events"
  @poll_members "campaign_group_polls"

  @doc "Returns the groups of a project, ordered by position and name."
  @spec list_groups(Keila.Projects.Project.id()) :: [Group.t()]
  def list_groups(project_id) do
    from(g in Group,
      where: g.project_id == ^project_id,
      order_by: [asc: g.position, asc: fragment("lower(?)", g.name)]
    )
    |> Repo.all()
  end

  @doc """
  Returns the groups of a project with the numbers of their campaigns, events
  and date polls.
  """
  @spec list_groups_with_counts(Keila.Projects.Project.id()) :: [
          {Group.t(),
           %{campaigns: non_neg_integer(), events: non_neg_integer(), polls: non_neg_integer()}}
        ]
  def list_groups_with_counts(project_id) do
    campaigns = member_counts(project_id, @members)
    events = member_counts(project_id, @event_members)
    polls = member_counts(project_id, @poll_members)

    Enum.map(list_groups(project_id), fn group ->
      {group,
       %{
         campaigns: Map.get(campaigns, group.id, 0),
         events: Map.get(events, group.id, 0),
         polls: Map.get(polls, group.id, 0)
       }}
    end)
  end

  defp member_counts(project_id, table) do
    from(g in Group,
      join: m in ^table,
      on: m.group_id == g.id,
      where: g.project_id == ^project_id,
      group_by: g.id,
      select: {g.id, count()}
    )
    |> Repo.all()
    |> Map.new()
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
    campaign_ids = project_item_ids(Campaign, group.project_id, campaign_ids)
    group_id = raw_group_id(group)

    Repo.transaction(fn ->
      lock_group!(group)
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
    case project_item_ids(Campaign, group.project_id, [campaign_id]) do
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

  @doc "Returns the events of a group, latest date first."
  @spec list_events(Group.t()) :: [Event.t()]
  def list_events(%Group{} = group) do
    from(e in Event,
      join: m in @event_members,
      on: m.event_id == e.id,
      join: g in Group,
      on: g.id == m.group_id,
      where: g.id == ^group.id and e.project_id == g.project_id,
      order_by: [desc: e.starts_at]
    )
    |> Repo.all()
  end

  @doc "Returns the date polls of a group, newest first."
  @spec list_polls(Group.t()) :: [Poll.t()]
  def list_polls(%Group{} = group) do
    from(p in Poll,
      join: m in @poll_members,
      on: m.poll_id == p.id,
      join: g in Group,
      on: g.id == m.group_id,
      where: g.id == ^group.id and p.project_id == g.project_id,
      order_by: [desc: p.inserted_at, desc: p.id]
    )
    |> Repo.all()
  end

  @doc """
  Sets the events of a group. Events of other projects are ignored. Returns
  the number of events in the group.
  """
  @spec set_events(Group.t(), [Event.id()]) :: {:ok, non_neg_integer()}
  def set_events(%Group{} = group, ids),
    do: set_members(group, @event_members, :event_id, Event, ids)

  @doc """
  Sets the date polls of a group. Polls of other projects are ignored. Returns
  the number of polls in the group.
  """
  @spec set_polls(Group.t(), [Poll.id()]) :: {:ok, non_neg_integer()}
  def set_polls(%Group{} = group, ids),
    do: set_members(group, @poll_members, :poll_id, Poll, ids)

  defp set_members(group, table, column, schema, ids) do
    ids = project_item_ids(schema, group.project_id, ids)
    group_id = raw_group_id(group)
    rows = Enum.map(ids, &%{:group_id => group_id, column => &1})

    Repo.transaction(fn ->
      lock_group!(group)
      from(m in table, where: m.group_id == ^group_id) |> Repo.delete_all()
      Repo.insert_all(table, rows)
      length(rows)
    end)
  end

  @typedoc "What a group can hold."
  @type kind :: :campaign | :event | :poll

  @doc "Returns the IDs of the groups an item is in."
  @spec group_ids_of(kind(), term()) :: [Group.id()]
  def group_ids_of(kind, item_id) do
    {table, column, schema} = members(kind)
    {:ok, raw_item_id} = schema.__schema__(:type, :id).dump(item_id)

    from(g in Group,
      join: m in ^table,
      on: m.group_id == g.id,
      where: field(m, ^column) == ^raw_item_id,
      select: g.id
    )
    |> Repo.all()
  end

  @doc """
  Sets the groups of one item from the fields of a form: `"ids"` are the
  chosen groups and `"new"` the name of a group to create (an existing group of
  that name is used instead). Without `"present"` nothing changes, so a form
  without the field leaves the groups alone. Groups and items of other
  projects are ignored.

  The chosen groups are set even when the new name is refused.
  """
  @spec file_item(Keila.Projects.Project.id(), kind(), term(), map() | nil) ::
          :ok | {:error, Ecto.Changeset.t()}
  def file_item(project_id, kind, item_id, %{"present" => _} = params) do
    {table, column, schema} = members(kind)

    case project_item_ids(schema, project_id, [item_id]) do
      [raw_item_id] -> set_groups_of(project_id, {table, column}, raw_item_id, params)
      [] -> :ok
    end
  end

  def file_item(_project_id, _kind, _item_id, _params), do: :ok

  defp set_groups_of(project_id, {table, column}, raw_item_id, params) do
    chosen = List.wrap(params["ids"])
    groups = list_groups(project_id)
    selected = Enum.filter(groups, &(&1.id in chosen))

    {selected, result} =
      case find_or_create_group(project_id, groups, params["new"]) do
        {:ok, nil} -> {selected, :ok}
        {:ok, group} -> {Enum.uniq_by([group | selected], & &1.id), :ok}
        error -> {selected, error}
      end

    group_ids = Enum.map(list_groups(project_id), &raw_group_id/1)
    rows = Enum.map(selected, &%{:group_id => raw_group_id(&1), column => raw_item_id})

    {:ok, _} =
      Repo.transaction(fn ->
        from(m in table, where: field(m, ^column) == ^raw_item_id and m.group_id in ^group_ids)
        |> Repo.delete_all()

        Repo.insert_all(table, rows, on_conflict: :nothing)
      end)

    result
  end

  defp find_or_create_group(project_id, groups, name) do
    case String.trim(to_string(name)) do
      "" ->
        {:ok, nil}

      name ->
        wanted = String.downcase(name)

        case Enum.find(groups, &(String.downcase(&1.name) == wanted)) do
          nil -> create_group(project_id, %{"name" => name})
          group -> {:ok, group}
        end
    end
  end

  defp members(:campaign), do: {@members, :campaign_id, Campaign}
  defp members(:event), do: {@event_members, :event_id, Event}
  defp members(:poll), do: {@poll_members, :poll_id, Poll}

  @typedoc "One point in the timeline of a group."
  @type timeline_entry :: %{kind: atom(), at: DateTime.t(), item: struct()}

  @doc """
  Returns the emails and dates of the given items of a group, newest first:
  campaigns, the invitations and the date of each event, the start and the end
  of each date poll.
  """
  @spec timeline([Campaign.t()], [Event.t()], [Poll.t()]) :: [timeline_entry()]
  def timeline(campaigns, events, polls) do
    (Enum.map(campaigns, &campaign_entry/1) ++
       Enum.flat_map(events, &event_entries/1) ++ Enum.flat_map(polls, &poll_entries/1))
    |> Enum.sort_by(& &1.at, {:desc, DateTime})
  end

  defp campaign_entry(%Campaign{sent_at: %DateTime{} = at} = campaign),
    do: entry(:campaign_sent, at, campaign)

  defp campaign_entry(%Campaign{scheduled_for: %DateTime{} = at} = campaign),
    do: entry(:campaign_scheduled, at, campaign)

  defp campaign_entry(campaign), do: entry(:campaign_draft, campaign.updated_at, campaign)

  defp event_entries(event) do
    invitation =
      if event.invitations_sent_at,
        do: [entry(:invitation, event.invitations_sent_at, event)],
        else: []

    [entry(:event, event.starts_at, event) | invitation]
  end

  defp poll_entries(%Poll{opened_at: nil} = poll),
    do: [entry(:poll_draft, poll.inserted_at, poll)]

  defp poll_entries(poll) do
    ending =
      case poll.closed_at || poll.closes_at do
        nil -> []
        at -> [entry(:poll_end, at, poll)]
      end

    [entry(:poll_start, poll.opened_at, poll) | ending]
  end

  defp entry(kind, %NaiveDateTime{} = at, item),
    do: entry(kind, DateTime.from_naive!(at, "Etc/UTC"), item)

  defp entry(kind, at, item), do: %{kind: kind, at: at, item: item}

  # Raw integer IDs of the given items that belong to the project.
  defp project_item_ids(_schema, _project_id, []), do: []

  defp project_item_ids(schema, project_id, ids) do
    id_type = schema.__schema__(:type, :id)

    ids =
      Enum.flat_map(ids, fn id ->
        case Ecto.Type.cast(id_type, id) do
          {:ok, id} -> if match?({:ok, _}, id_type.dump(id)), do: [id], else: []
          _ -> []
        end
      end)

    from(i in schema,
      where: i.project_id == ^project_id and i.id in ^ids,
      select: type(i.id, :integer)
    )
    |> Repo.all()
  end

  defp lock_group!(group) do
    from(g in Group,
      where: g.id == ^group.id and g.project_id == ^group.project_id,
      select: g.id,
      lock: "FOR NO KEY UPDATE"
    )
    |> Repo.one!()
  end

  defp raw_group_id(%Group{id: id}) do
    {:ok, raw} = Group.Id.dump(id)
    raw
  end
end
