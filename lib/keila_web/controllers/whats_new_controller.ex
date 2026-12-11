defmodule KeilaWeb.WhatsNewController do
  @moduledoc """
  Page "What's new" in the account menu: the notes of all versions, newest
  first (`Keila.WhatsNew`).
  """
  use KeilaWeb, :controller

  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params) do
    conn
    |> assign(:entries, Keila.WhatsNew.list(Gettext.get_locale()))
    |> put_meta(:title, dgettext("eventletter", "What's new"))
    |> render("index.html")
  end
end
