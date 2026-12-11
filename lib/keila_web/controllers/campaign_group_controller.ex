defmodule KeilaWeb.CampaignGroupController do
  @moduledoc """
  Campaign groups of a project (ADR 0016): list, create, rename, delete and
  choose the campaigns of a group. Groups and campaigns of other projects are
  never found.
  """
  use KeilaWeb, :controller

  alias Keila.CampaignGroups
  alias Keila.CampaignStats
  alias Keila.CampaignGroups.Group
  alias Keila.Mailings

  plug :load_group when action in [:show, :update, :delete, :set_campaigns]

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

  def show(conn, _params) do
    group = conn.assigns.group
    project = current_project(conn)
    campaigns = CampaignGroups.list_campaigns(group)
    member_ids = campaigns |> Enum.map(& &1.id) |> MapSet.new()
    rows = CampaignStats.rows(campaigns)

    conn
    |> assign(:campaigns, campaigns)
    |> assign(:stats_rows, rows)
    |> assign(:stats_summary, CampaignStats.summary(rows))
    |> assign(:stats_months, CampaignStats.by_month(rows))
    |> assign(:all_campaigns, Mailings.get_project_campaigns(project.id))
    |> assign(:member_ids, member_ids)
    |> assign(:changeset, Group.changeset(group, %{}))
    |> put_meta(:title, group.name)
    |> render("show.html")
  end

  def update(conn, params) do
    group = conn.assigns.group
    project = current_project(conn)

    case CampaignGroups.update_group(group, params["group"] || %{}) do
      {:ok, group} ->
        conn
        |> put_flash(:info, dgettext("eventletter", "Dossier saved."))
        |> redirect(to: Routes.campaign_group_path(conn, :show, project.id, group.id))

      {:error, changeset} ->
        conn
        |> put_flash(:error, error_message(changeset))
        |> redirect(to: Routes.campaign_group_path(conn, :show, project.id, group.id))
    end
  end

  def delete(conn, _params) do
    :ok = CampaignGroups.delete_group(conn.assigns.group)

    conn
    |> put_flash(:info, dgettext("eventletter", "Dossier deleted. Its campaigns stay."))
    |> redirect(to: Routes.campaign_group_path(conn, :index, current_project(conn).id))
  end

  def set_campaigns(conn, params) do
    group = conn.assigns.group
    ids = params |> Map.get("campaign_ids", []) |> List.wrap() |> Enum.filter(&is_binary/1)
    {:ok, count} = CampaignGroups.set_campaigns(group, ids)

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
    |> redirect(to: Routes.campaign_group_path(conn, :show, current_project(conn).id, group.id))
  end

  defp render_index(conn, changeset) do
    conn
    |> assign(:groups, CampaignGroups.list_groups_with_counts(current_project(conn).id))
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
