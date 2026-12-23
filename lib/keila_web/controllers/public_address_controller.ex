defmodule KeilaWeb.PublicAddressController do
  @moduledoc """
  Switches the address with the id of a form, an archive page or a
  registration page off and on, see `Keila.PublicAddress`. Not listed in
  `KeilaWeb.EventletterPermissions`, so it needs the right to manage.
  """
  use KeilaWeb, :controller
  alias Keila.{Contacts, Events, Mailings, PublicAddress}

  def form(conn, %{"id" => id} = params) do
    form = Contacts.get_project_form(conn.assigns.current_project.id, id)
    change(conn, form, params, &Routes.form_path(conn, :edit, &1.project_id, &1.id))
  end

  def campaign(conn, %{"id" => id} = params) do
    campaign = Mailings.get_project_campaign(conn.assigns.current_project.id, id)
    change(conn, campaign, params, &Routes.campaign_path(conn, :share, &1.project_id, &1.id))
  end

  def event(conn, %{"id" => id} = params) do
    event = Events.get_project_event(conn.assigns.current_project.id, id)
    change(conn, event, params, &Routes.event_path(conn, :show, &1.project_id, &1.id))
  end

  defp change(_conn, nil, _params, _back), do: raise(KeilaWeb.NotFoundError)

  defp change(conn, record, %{"enabled" => enabled}, back) when enabled in ["true", "false"] do
    case PublicAddress.set_id_address(record, enabled == "true") do
      {:ok, _} -> redirect(conn, to: back.(record))
      :error -> raise KeilaWeb.NotFoundError
    end
  end
end
