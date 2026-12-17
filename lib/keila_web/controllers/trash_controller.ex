defmodule KeilaWeb.TrashController do
  @moduledoc """
  Trash of a project (ADR 0015): lists deleted items, restores them or
  deletes them for good. Only entries of the current project are found.
  """
  use KeilaWeb, :controller

  require Logger

  alias Keila.Trash
  alias KeilaWeb.TrashView

  def index(conn, params) do
    project = current_project(conn)
    kind = TrashView.kind_param(params["kind"])
    page = parse_page(params["page"])

    conn
    |> assign(:kind, kind)
    |> assign(:entries, list_page(project.id, kind, page))
    |> assign(:counts, Trash.counts(project.id))
    |> put_meta(:title, dgettext("eventletter", "Trash"))
    |> render("index.html")
  end

  # A page beyond the end, e.g. after its last entry was removed, shows the
  # last page that has entries.
  defp list_page(project_id, kind, page) do
    case Trash.list(project_id, kind: kind, page: page) do
      %{data: [], page_count: pages} when pages > 0 ->
        Trash.list(project_id, kind: kind, page: pages - 1)

      entries ->
        entries
    end
  end

  def apply(conn, params) do
    project = current_project(conn)
    {action, ids} = parse_action(params)

    conn =
      case action do
        :restore -> restore(conn, project.id, ids)
        :delete -> delete(conn, project.id, ids)
        nil -> put_flash(conn, :info, dgettext("eventletter", "Nothing selected."))
      end

    redirect(conn, to: back_path(conn, project.id, params))
  end

  # A button of one row sends "item" => "restore:ID" or "delete:ID". The
  # buttons for the selection send "action" with the checked "ids".
  defp parse_action(%{"item" => item}) when is_binary(item) do
    case String.split(item, ":", parts: 2) do
      ["restore", id] -> {:restore, [id]}
      ["delete", id] -> {:delete, [id]}
      _ -> {nil, []}
    end
  end

  defp parse_action(%{"action" => action, "ids" => ids}) when is_list(ids) and ids != [] do
    ids = Enum.filter(ids, &is_binary/1)

    case action do
      "restore" -> {:restore, ids}
      "delete" -> {:delete, ids}
      _ -> {nil, []}
    end
  end

  defp parse_action(_params), do: {nil, []}

  defp restore(conn, project_id, ids) do
    results = Enum.map(ids, &Trash.restore(project_id, &1))
    restored = Enum.count(results, &match?({:ok, _}, &1))
    errors = for {:error, reason} <- results, do: reason
    log(conn, project_id, "restored", for({:ok, entry} <- results, do: entry.kind))

    conn =
      if restored > 0,
        do:
          put_flash(
            conn,
            :info,
            dngettext(
              "eventletter",
              "%{count} item restored. Its history was not kept.",
              "%{count} items restored. Their history was not kept.",
              restored
            )
          ),
        else: conn

    case errors do
      [] -> conn
      _ -> put_flash(conn, :error, TrashView.restore_error_message(errors))
    end
  end

  defp delete(conn, project_id, ids) do
    kinds = Trash.delete(project_id, ids)
    log(conn, project_id, "deleted for good", kinds)
    count = length(kinds)

    put_flash(
      conn,
      :info,
      dngettext(
        "eventletter",
        "%{count} item deleted for good.",
        "%{count} items deleted for good.",
        count
      )
    )
  end

  # Who did what and when, with the kinds of items but without their content.
  defp log(_conn, _project_id, _action, []), do: :ok

  defp log(conn, project_id, action, kinds) do
    summary =
      kinds |> Enum.frequencies() |> Enum.map_join(", ", fn {kind, n} -> "#{n} #{kind}" end)

    Logger.info(
      "Trash: user #{conn.assigns.current_user.id} #{action} #{summary} in project #{project_id}"
    )
  end

  defp back_path(conn, project_id, params) do
    query =
      %{"kind" => TrashView.kind_param(params["kind"]), "page" => params["page"]}
      |> Enum.reject(fn {_, v} -> v in [nil, ""] end)
      |> Map.new()

    Routes.trash_path(conn, :index, project_id, query)
  end

  defp parse_page(page) when is_binary(page) do
    case Integer.parse(page) do
      {n, ""} when n > 0 -> n - 1
      _ -> 0
    end
  end

  defp parse_page(_), do: 0

  defp current_project(conn), do: conn.assigns.current_project
end
