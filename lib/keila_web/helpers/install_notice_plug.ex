defmodule KeilaWeb.InstallNoticePlug do
  @moduledoc """
  Sends an administrator to the page "Important notes before the start" until
  the notice has been acknowledged once for the instance (ADR 0033,
  `Keila.Notices`). Called by `KeilaWeb.AuthSession.RequireAuthPlug`, so it
  only reaches the screens behind the sign-in, never public pages.
  """
  import Plug.Conn

  @notice_path "/admin/notice"
  @free_paths [@notice_path, "/auth/logout"]

  @spec call(Plug.Conn.t()) :: Plug.Conn.t()
  def call(%{assigns: %{is_admin?: true}, request_path: path} = conn)
      when path not in @free_paths do
    if Keila.Notices.install_notice_enabled?() and Keila.Notices.install_pending?() do
      conn
      |> Phoenix.Controller.redirect(to: @notice_path)
      |> halt()
    else
      conn
    end
  end

  def call(conn), do: conn
end
