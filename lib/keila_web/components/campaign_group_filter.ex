defmodule KeilaWeb.CampaignGroupFilter do
  @moduledoc """
  Campaign groups in Keila's campaign list (ADR 0016): a filter by group
  (`?dossier=`) and the groups of each campaign as small labels.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend

  alias Keila.CampaignGroups
  alias KeilaWeb.Router.Helpers, as: Routes

  @doc """
  Filters `campaigns` by the dossier in `params["dossier"]` and assigns
  `:campaign_groups`, `:campaign_group` and `:campaign_group_map`. An unknown
  group or one of another project shows all campaigns.
  """
  @spec apply(Plug.Conn.t(), list(), map()) :: {Plug.Conn.t(), list()}
  def apply(conn, campaigns, params) do
    project = conn.assigns.current_project
    groups = CampaignGroups.list_groups(project.id)
    group = Enum.find(groups, &(&1.id == params["dossier"]))

    campaigns =
      if group do
        ids = group |> CampaignGroups.campaign_ids() |> MapSet.new()
        Enum.filter(campaigns, &MapSet.member?(ids, &1.id))
      else
        campaigns
      end

    conn =
      conn
      |> Plug.Conn.assign(:campaign_groups, groups)
      |> Plug.Conn.assign(:campaign_group, group)
      |> Plug.Conn.assign(:campaign_group_map, CampaignGroups.groups_by_campaign(campaigns))

    {conn, campaigns}
  end

  attr :conn, :map, required: true
  attr :project, :map, required: true
  attr :groups, :list, required: true
  attr :current, :map, default: nil
  attr :empty?, :boolean, default: false

  @doc "Links to filter the campaign list by group."
  def bar(assigns) do
    ~H"""
    <nav
      :if={@groups != []}
      class="container flex flex-wrap items-center gap-x-4 gap-y-2 mb-4"
      aria-label={dgettext("eventletter", "Dossiers")}
      id="campaign-group-filter"
    >
      <a
        href={Routes.campaign_path(@conn, :index, @project.id)}
        class={"button button--text " <> if(is_nil(@current), do: "underline", else: "")}
        aria-current={if is_nil(@current), do: "page"}
      >
        {dgettext("eventletter", "All campaigns")}
      </a>
      <a
        :for={group <- @groups}
        href={Routes.campaign_path(@conn, :index, @project.id, dossier: group.id)}
        class={"button button--text " <> if(@current && @current.id == group.id, do: "underline", else: "")}
        aria-current={if @current && @current.id == group.id, do: "page"}
        data-group={group.id}
      >
        {group.name}
      </a>
      <a
        href={Routes.campaign_group_path(@conn, :index, @project.id)}
        class="button button--text text-sm text-gray-400"
      >
        {dgettext("eventletter", "Manage dossiers")}
      </a>
    </nav>
    <p :if={@current && @empty?} class="container text-gray-400 mb-4" id="campaign-group-empty">
      {dgettext("eventletter", "No campaigns in this dossier yet.")}
    </p>
    """
  end

  attr :groups, :list, required: true

  @doc "The groups of one campaign as small labels."
  def badges(assigns) do
    ~H"""
    <p :if={@groups != []} class="flex flex-wrap gap-2 mb-1" data-campaign-groups>
      <span :for={group <- @groups} class="text-xs px-2 py-0.5 rounded bg-gray-700 text-gray-200">
        {group.name}
      </span>
    </p>
    """
  end
end
