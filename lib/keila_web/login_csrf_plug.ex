defmodule KeilaWeb.LoginCsrfPlug do
  @moduledoc """
  Protects the pages of the browser pipeline against forged requests, like
  `Phoenix.Controller.protect_from_forgery/2`.

  A sign-in form that was open for a long time, for example in a tab that
  stayed in the background on a phone, carries a token that is no longer
  valid. For this one form, the user is sent back to the sign-in page with a
  note instead of seeing an error page. All other requests are handled as
  before.
  """

  import Plug.Conn
  alias Plug.CSRFProtection.InvalidCSRFTokenError

  @login_path "/auth/login"

  def init(opts), do: opts

  def call(conn, opts) do
    Phoenix.Controller.protect_from_forgery(conn, opts)
  rescue
    error in InvalidCSRFTokenError ->
      if login_form?(conn) do
        conn
        |> Phoenix.Controller.redirect(to: @login_path <> "?expired=1")
        |> halt()
      else
        reraise error, __STACKTRACE__
      end
  end

  defp login_form?(conn), do: conn.method == "POST" and conn.request_path == @login_path
end
