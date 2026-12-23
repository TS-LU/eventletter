defmodule KeilaWeb.LiveOriginPlug do
  @moduledoc """
  Eventletter: answers whether the live connection is accepted from the address
  the browser has opened.

  A page cannot see why its WebSocket was refused. After a failed connection it
  sends `POST /live-origin`; the browser adds the `Origin` header, which is
  checked exactly like the one of the WebSocket. The answer is `204` if the
  address is accepted and `403` if not. Nothing is read or changed.
  """

  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%Plug.Conn{method: "POST", path_info: ["live-origin"]} = conn, _opts) do
    conn =
      Phoenix.Socket.Transport.check_origin(conn, __MODULE__, KeilaWeb.Endpoint, [], & &1)

    status = if conn.halted, do: 403, else: 204

    conn |> send_resp(status, "") |> halt()
  end

  def call(conn, _opts), do: conn
end
