defmodule KeilaWeb.Mcp.SignInReturn do
  @moduledoc """
  Leads back to the connection of an AI assistant after the sign-in (ADR 0042).

  Every way to sign in clears the session and ends on the list of projects. The
  address is therefore kept in a signed cookie of its own for ten minutes, and
  only an address of the connection page is ever stored.
  """
  import Plug.Conn
  use KeilaWeb.Gettext

  @cookie "_el_connect"
  @path "/oauth/authorize"
  @max_age 600
  @max_bytes 2500

  def init(opts), do: opts

  # Not signed in: remember the address, `RequireAuthPlug` does the rest
  def call(%{request_path: @path, method: "GET", assigns: %{current_user: nil}} = conn, _opts) do
    if Keila.Mcp.enabled?() and byte_size(conn.query_string) <= @max_bytes do
      conn
      |> put_resp_cookie(@cookie, conn.query_string, options())
      |> Phoenix.Controller.put_flash(
        :info,
        dgettext("eventletter", "Sign in to connect the assistant.")
      )
    else
      conn
    end
  end

  def call(%{request_path: @path} = conn, _opts), do: conn

  # The page after the sign-in
  def call(conn, _opts) do
    conn = fetch_cookies(conn, signed: [@cookie])

    case conn.cookies[@cookie] do
      query when is_binary(query) ->
        conn
        |> delete_resp_cookie(@cookie, options())
        |> Phoenix.Controller.redirect(to: @path <> "?" <> query)
        |> halt()

      _ ->
        conn
    end
  end

  defp options do
    [
      sign: true,
      max_age: @max_age,
      http_only: true,
      same_site: "Lax",
      secure: String.starts_with?(KeilaWeb.Endpoint.url(), "https://")
    ]
  end
end
