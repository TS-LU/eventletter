defmodule KeilaWeb.LicenceController do
  @moduledoc """
  Page "Licence and notices" in the account menu: the copyright holders, the
  missing warranty and where to read the licence, as section 5 (d) of the
  GNU AGPL asks of an interactive program.
  """
  use KeilaWeb, :controller

  @spec index(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def index(conn, _params) do
    conn
    |> assign(:source_code_url, Application.get_env(:keila, :source_code_url))
    |> put_meta(:title, dgettext("eventletter", "Licence and notices"))
    |> render("index.html")
  end
end
