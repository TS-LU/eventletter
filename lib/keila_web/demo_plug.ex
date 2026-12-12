defmodule KeilaWeb.DemoPlug do
  @moduledoc """
  Locks pages in the demo instance (ADR 0021). Does nothing when `DEMO_MODE`
  is not set.
  """
  @behaviour Plug
  import Plug.Conn
  import Phoenix.Controller, only: [put_flash: 3, redirect: 2]
  use Gettext, backend: KeilaWeb.Gettext.Backend

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    if Keila.Demo.enabled?() and Keila.Demo.locked?(conn.method, conn.path_info) do
      conn
      |> put_flash(:error, dgettext("eventletter", "Locked in the demo."))
      |> redirect(to: back_path(conn.path_info))
      |> halt()
    else
      conn
    end
  end

  # Where a locked request leads: the account page, the page of the project or
  # the list of projects. The page must not redirect again, or the message is
  # lost.
  defp back_path(["account" | _]), do: "/account"

  defp back_path(["projects", id | _]) when id != "new" do
    if id =~ ~r/^[A-Za-z0-9_]+$/, do: "/projects/" <> id, else: "/projects"
  end

  defp back_path(_), do: "/projects"
end
