defmodule KeilaWeb.InstanceKeyController do
  @moduledoc """
  The page "Instance keys" for instance administrators (ADR 0036): create,
  list and revoke keys, and the history.
  """
  use KeilaWeb, :controller
  alias Keila.InstanceKeys

  plug :authorize

  def index(conn, _params), do: render_index(conn, nil, nil)

  def create(conn, params) do
    form = params["instance_key"] || %{}

    attrs = %{
      name: form["name"],
      rights: List.wrap(form["rights"]),
      days: parse_days(form["days"]),
      allowed_cidrs: String.split(to_string(form["allowed_cidrs"]), [",", "\n", " "], trim: true),
      user_id: conn.assigns.current_user.id
    }

    case KeilaWeb.StepUp.confirm(conn.assigns.current_user, params["step_up"]) do
      :ok ->
        create_key(conn, attrs, form)

      {:error, _field, message} ->
        conn
        |> put_status(400)
        |> assign(:key_form, form)
        |> assign(:step_up_error, message)
        |> render_index(nil, nil)
    end
  end

  defp create_key(conn, attrs, form) do
    case InstanceKeys.create(attrs) do
      # The page with the key must not stay in a cache of the browser.
      {:ok, token} ->
        conn |> put_resp_header("cache-control", "no-store") |> render_index(token, nil)

      {:error, field} ->
        conn |> put_status(400) |> assign(:key_form, form) |> render_index(nil, field)
    end
  end

  def delete(conn, %{"id" => id}) do
    InstanceKeys.revoke(id)
    redirect(conn, to: Routes.instance_key_path(conn, :index))
  end

  defp render_index(conn, new_token, error) do
    conn
    |> assign(:keys, InstanceKeys.list())
    |> assign(:events, InstanceKeys.events())
    |> assign(:new_token, new_token)
    |> assign(:error, error)
    |> assign(:enabled?, InstanceKeys.enabled?())
    |> put_meta(:title, dgettext("eventletter", "Instance keys"))
    |> render("index.html")
  end

  defp parse_days(value) do
    case Integer.parse(to_string(value)) do
      {days, ""} -> days
      _ -> nil
    end
  end

  defp authorize(conn, _) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
