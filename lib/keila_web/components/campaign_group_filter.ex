defmodule KeilaWeb.CampaignGroupFilter do
  @moduledoc """
  Campaign groups in Keila's campaign list (ADR 0016): a filter by group
  (`?dossier=`) and the groups of each campaign as links to the dossier.
  """
  use Phoenix.Component
  use Gettext, backend: KeilaWeb.Gettext.Backend
  import KeilaWeb.IconHelper, only: [render_icon: 1]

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
      class="container el-tabs mb-4"
      aria-label={dgettext("eventletter", "Dossiers")}
      id="campaign-group-filter"
    >
      <a
        href={Routes.campaign_path(@conn, :index, @project.id)}
        class="el-tab"
        aria-current={if is_nil(@current), do: "page"}
      >
        {dgettext("eventletter", "All campaigns")}
      </a>
      <a
        :for={group <- @groups}
        href={Routes.campaign_path(@conn, :index, @project.id, dossier: group.id)}
        class="el-tab"
        aria-current={if @current && @current.id == group.id, do: "page"}
        data-group={group.id}
      >
        {group.name}
      </a>
      <a
        href={Routes.campaign_group_path(@conn, :index, @project.id)}
        class="el-tab el-tab--aside"
      >
        {dgettext("eventletter", "Manage dossiers")}
      </a>
    </nav>
    <p :if={@current && @empty?} class="container text-gray-400 mb-4" id="campaign-group-empty">
      {dgettext("eventletter", "No campaigns in this dossier yet.")}
    </p>
    """
  end

  attr :project, :map, required: true
  attr :groups, :list, required: true

  @doc "The dossiers of one campaign, each a link to the dossier."
  def badges(assigns) do
    ~H"""
    <p :if={@groups != []} class="el-dossiers" data-campaign-groups>
      <span class="el-dossiers__label">
        {dngettext("eventletter", "Dossier", "Dossiers", length(@groups))}
      </span>
      <a
        :for={group <- @groups}
        href={Routes.campaign_group_path(KeilaWeb.Endpoint, :show, @project.id, group.id)}
        class="el-dossier"
      >
        <span class="el-dossier__icon">{render_icon(:folder)}</span>
        <span class="el-dossier__name">{group.name}</span>
      </a>
    </p>
    """
  end
end
