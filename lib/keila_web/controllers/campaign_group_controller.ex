defmodule KeilaWeb.CampaignGroupController do
  @moduledoc """
  Dossiers of a project (ADR 0016, ADR 0023): list, create, rename, delete and
  choose the campaigns, events and date polls of a dossier. Dossiers and items
  of other projects are never found.
  """
  use KeilaWeb, :controller

  alias Keila.CampaignGroups
  alias Keila.CampaignGroups.Group
  alias Keila.CampaignStats
  alias Keila.DossierStats
  alias Keila.Events
  alias Keila.Mailings
  alias Keila.Polls

  @tabs [:timeline, :emails, :events, :polls, :statistics, :settings]

  plug :load_group
       when action in [:show, :update, :delete, :set_campaigns, :set_events, :set_polls]

  def index(conn, _params) do
    render_index(conn, Group.changeset(%Group{}, %{}))
  end

  def create(conn, params) do
    project = current_project(conn)

    case CampaignGroups.create_group(project.id, params["group"] || %{}) do
      {:ok, group} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Dossier created."))
        |> redirect(to: Routes.campaign_group_path(conn, :show, project.id, group.id))

      {:error, changeset} ->
        conn
        |> put_status(400)
        |> render_index(changeset)
    end
  end

  def show(conn, params) do
    group = conn.assigns.group
    tab = Enum.find(@tabs, :timeline, &(to_string(&1) == params["tab"]))
    campaigns = CampaignGroups.list_campaigns(group)
    events = CampaignGroups.list_events(group)
    polls = CampaignGroups.list_polls(group)

    conn
    |> assign(:tabs, @tabs)
    |> assign(:tab, tab)
    |> assign(:campaigns, campaigns)
    |> assign(:events, events)
    |> assign(:polls, polls)
    |> assign_tab(tab)
    |> assign(:changeset, Group.changeset(group, %{}))
    |> put_meta(:title, group.name)
    |> render("show.html")
  end

  defp assign_tab(conn, :timeline) do
    %{campaigns: campaigns, events: events, polls: polls} = conn.assigns
    assign(conn, :timeline, CampaignGroups.timeline(campaigns, events, polls))
  end

  defp assign_tab(conn, :emails),
    do: assign(conn, :all_items, Mailings.get_project_campaigns(current_project(conn).id))

  defp assign_tab(conn, :statistics) do
    rows = CampaignStats.rows(conn.assigns.campaigns)

    conn
    |> assign(:stats_rows, rows)
    |> assign(:stats_summary, CampaignStats.summary(rows))
    |> assign(:stats_months, CampaignStats.by_month(rows))
    |> assign(:stats_days, DossierStats.first_week(rows))
    |> assign(:stats_links, DossierStats.links(rows))
    |> assign(:stats_events, DossierStats.events(conn.assigns.events))
    |> assign(:stats_polls, DossierStats.polls(conn.assigns.polls))
  end

  defp assign_tab(conn, :events) do
    events =
      Events.get_project_events(current_project(conn).id, period: :all, include_archived: true)

    assign(conn, :all_items, Enum.sort_by(events, & &1.starts_at, {:desc, DateTime}))
  end

  defp assign_tab(conn, :polls) do
    project_id = current_project(conn).id

    assign(
      conn,
      :all_items,
      Polls.list_project_polls(project_id) ++
        Polls.list_project_polls(project_id, archived: true)
    )
  end

  defp assign_tab(conn, :settings), do: conn

  def update(conn, params) do
    group = conn.assigns.group

    case CampaignGroups.update_group(group, params["group"] || %{}) do
      {:ok, group} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Dossier saved."))
        |> redirect(to: tab_path(conn, group, :settings))

      {:error, changeset} ->
        conn
        |> put_flash(:error, error_message(changeset))
        |> redirect(to: tab_path(conn, group, :settings))
    end
  end

  def delete(conn, _params) do
    :ok = CampaignGroups.delete_group(conn.assigns.group)

    conn
    |> put_flash(:info, dgettext("eventletter", "Dossier deleted. What was in it stays."))
    |> redirect(to: Routes.campaign_group_path(conn, :index, current_project(conn).id))
  end

  def set_campaigns(conn, params) do
    group = conn.assigns.group
    {:ok, count} = CampaignGroups.set_campaigns(group, ids(params, "campaign_ids"))

    conn
    |> put_flash(
      :info,
      dngettext(
        "eventletter",
        "The dossier now has %{count} campaign.",
        "The dossier now has %{count} campaigns.",
        count
      )
    )
    |> redirect(to: tab_path(conn, group, :emails))
  end

  def set_events(conn, params) do
    group = conn.assigns.group
    {:ok, count} = CampaignGroups.set_events(group, ids(params, "event_ids"))

    conn
    |> put_flash(
      :info,
      dngettext(
        "eventletter",
        "The dossier now has %{count} event.",
        "The dossier now has %{count} events.",
        count
      )
    )
    |> redirect(to: tab_path(conn, group, :events))
  end

  def set_polls(conn, params) do
    group = conn.assigns.group
    {:ok, count} = CampaignGroups.set_polls(group, ids(params, "poll_ids"))

    conn
    |> put_flash(
      :info,
      dngettext(
        "eventletter",
        "The dossier now has %{count} date poll.",
        "The dossier now has %{count} date polls.",
        count
      )
    )
    |> redirect(to: tab_path(conn, group, :polls))
  end

  defp ids(params, key),
    do: params |> Map.get(key, []) |> List.wrap() |> Enum.filter(&is_binary/1)

  defp tab_path(conn, group, tab) do
    Routes.campaign_group_path(conn, :show, current_project(conn).id, group.id, tab: tab)
  end

  defp render_index(conn, changeset) do
    groups = CampaignGroups.list_groups_with_counts(current_project(conn).id)

    conn
    |> assign(:groups, groups)
    |> assign(:comparison, DossierStats.comparison(Enum.map(groups, &elem(&1, 0))))
    |> assign(:changeset, changeset)
    |> put_meta(:title, dgettext("eventletter", "Dossiers"))
    |> render("index.html")
  end

  defp error_message(changeset) do
    if match?({_, [constraint: :unique, constraint_name: _]}, changeset.errors[:name]),
      do: dgettext("eventletter", "A dossier with this name exists already."),
      else: dgettext("eventletter", "Please enter a name of up to 80 characters.")
  end

  defp load_group(conn, _opts) do
    case CampaignGroups.get_project_group(current_project(conn).id, conn.path_params["id"]) do
      nil -> raise KeilaWeb.NotFoundError
      group -> assign(conn, :group, group)
    end
  end

  defp current_project(conn), do: conn.assigns.current_project
end
