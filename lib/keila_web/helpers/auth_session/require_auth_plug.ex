defmodule KeilaWeb.AuthSession.RequireAuthPlug do
  @moduledoc """
  Plug for ensuring there is an active authenticated session.

  Redirects to login route if there is no authenticated session.
  Redirects to activate_required route if authenticated user has not
  been activated.

  ## Options
  - `allow_not_activated``- Allows non-activated users instead of redirecting
  them to the activated_required route. Defaults to `false`.
  """

  alias Keila.Auth.User
  alias KeilaWeb.Router.Helpers, as: Routes
  import Plug.Conn
  use KeilaWeb.Gettext

  @spec init(list()) :: list()
  def init(opts), do: opts

  @spec call(Plug.Conn.t(), list()) :: Plug.Conn.t()
  def call(conn, opts) do
    case conn.assigns.current_user do
      nil ->
        conn
        |> maybe_put_expired_flash()
        |> redirect_halt(:login)

      %User{activated_at: nil} ->
        if Keyword.get(opts, :allow_not_activated, false) do
          conn
        else
          redirect_halt(conn, :activate_required)
        end

      %User{} ->
        # Eventletter: an administrator reads the important notes once (ADR 0033)
        KeilaWeb.InstallNoticePlug.call(conn)
    end
  end

  # Eventletter: say why the sign-in page shows up again.
  defp maybe_put_expired_flash(%{assigns: %{session_expired?: true}} = conn) do
    Phoenix.Controller.put_flash(
      conn,
      :info,
      dgettext("eventletter", "You were signed out. Please sign in again.")
    )
  end

  defp maybe_put_expired_flash(conn), do: conn

  defp redirect_halt(conn, path) do
    conn
    |> Phoenix.Controller.redirect(to: Routes.auth_path(conn, path))
    |> halt()
  end
end
