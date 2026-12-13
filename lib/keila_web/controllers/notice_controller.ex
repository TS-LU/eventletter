defmodule KeilaWeb.NoticeController do
  @moduledoc """
  Page "Important notes before the start" for the administrator of an
  instance (ADR 0033): the text, a scroll area that has to be read to the end
  and the acknowledgement "taken note of". The notice adds no terms of use.
  """
  use KeilaWeb, :controller
  alias Keila.Notices

  plug :require_admin

  @spec install(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def install(conn, _params) do
    case Notices.install_notice(Gettext.get_locale()) do
      nil -> redirect(conn, to: "/")
      notice -> render_install(conn, notice, Notices.install_pending?())
    end
  end

  @spec acknowledge(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def acknowledge(conn, params) do
    notice = Notices.install_notice(Gettext.get_locale())

    cond do
      is_nil(notice) or not Notices.install_pending?() ->
        redirect(conn, to: "/")

      Notices.valid_acknowledgement?(notice, params["acknowledged"], params["hash"]) ->
        :ok = Notices.acknowledge(notice, conn.assigns.current_user)
        redirect(conn, to: "/")

      true ->
        conn
        |> put_status(400)
        |> assign(:error, true)
        |> render_install(notice, true)
    end
  end

  defp render_install(conn, notice, pending?) do
    conn
    |> assign(:notice, notice)
    |> assign(:pending?, pending?)
    |> assign(:acknowledgement, Notices.install_acknowledgement())
    |> put_meta(:title, dgettext("eventletter", "Important notes before the start"))
    |> render("install.html")
  end

  defp require_admin(conn, _opts) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end
end
