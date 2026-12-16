defmodule KeilaWeb.Api.Plugs.SendingHeld do
  @moduledoc "Refuses requests that would send while sending is held (ADR 0036)."
  @behaviour Plug

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _) do
    if Keila.Operations.Sending.held?() do
      conn |> KeilaWeb.Api.Errors.send_sending_held() |> Plug.Conn.halt()
    else
      conn
    end
  end
end
