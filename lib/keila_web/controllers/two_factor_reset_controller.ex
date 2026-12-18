defmodule KeilaWeb.TwoFactorResetController do
  @moduledoc """
  Lets an instance administrator remove the second factor of another user
  who lost the phone and the recovery codes (ADR 0013).

  The administrator confirms with their own password and their own code.
  An administrator without an own second factor is refused, so a stolen
  password alone is not enough. Attempts are limited per administrator. The own account cannot be reset here; for that the
  account settings or the operator command are the way.
  """
  use KeilaWeb, :controller
  require Logger
  alias Keila.{Auth, TwoFactor}

  @window_ms 15 * 60 * 1000
  @limit 10

  plug :require_admin
  plug :load_target
  plug :rate_limit when action in [:create]

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _params), do: render_page(conn, 200, nil)

  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, params) do
    admin = conn.assigns.current_user
    target = conn.assigns.target

    with :ok <- check_not_self(admin, target),
         :ok <- check_own_factor(admin),
         :ok <- check_password(admin, params),
         :ok <- check_own_code(admin, params),
         :ok <- TwoFactor.reset_by_operator(target.id) do
      KeilaWeb.LiveAuth.recheck(target.id)
      Logger.info("Two-factor sign-in of user #{target.id} reset by administrator #{admin.id}")

      conn
      |> put_flash(
        :info,
        dgettext("two_factor", "Two-factor sign-in was removed for %{email}.",
          email: target.email
        )
      )
      |> redirect(to: Routes.user_admin_path(conn, :index))
    else
      {:error, error} when error in [:own_account, :no_own_factor] ->
        render_page(conn, 403, error)

      {:error, error} ->
        render_page(conn, 400, error)
    end
  end

  defp require_admin(conn, _opts) do
    if conn.assigns[:is_admin?] == true, do: conn, else: raise(KeilaWeb.NotFoundError)
  end

  defp load_target(conn, _opts) do
    case Auth.get_user(conn.path_params["id"]) do
      %Auth.User{} = user -> assign(conn, :target, user)
      nil -> raise KeilaWeb.NotFoundError
    end
  rescue
    Ecto.Query.CastError -> raise KeilaWeb.NotFoundError
  end

  # Counted before the password is checked, per administrator. Behind a
  # reverse proxy the IP address would be the proxy's, so it is not used.
  defp rate_limit(conn, _opts) do
    bucket = "two-factor-reset:" <> to_string(conn.assigns.current_user.id)

    case ExRated.check_rate(bucket, @window_ms, @limit) do
      {:ok, _count} -> conn
      {:error, _limit} -> conn |> render_page(429, :rate_limited) |> halt()
    end
  end

  defp check_not_self(%{id: id}, %{id: id}), do: {:error, :own_account}
  defp check_not_self(_admin, _target), do: :ok

  defp check_password(admin, params) do
    password = get_in(params, ["two_factor", "password"]) || ""

    case Auth.find_user_by_credentials(%{"email" => admin.email, "password" => password}) do
      {:ok, %Auth.User{id: id}} when id == admin.id -> :ok
      _ -> {:error, :wrong_password}
    end
  end

  defp check_own_factor(admin) do
    if TwoFactor.code_required?(admin.id), do: :ok, else: {:error, :no_own_factor}
  end

  # Uses the failed-attempt counter and lock of the administrator's own
  # second factor.
  defp check_own_code(admin, params) do
    case TwoFactor.verify(admin.id, get_in(params, ["two_factor", "code"]) || "") do
      {:ok, _kind} -> :ok
      error -> error
    end
  end

  defp render_page(conn, status, error) do
    admin = conn.assigns.current_user
    target = conn.assigns.target

    conn
    |> put_status(status)
    |> assign(:error, error)
    |> assign(:own_account?, admin.id == target.id)
    |> assign(
      :target_has_factor?,
      TwoFactor.enabled?(target.id) or TwoFactor.setup_started?(target.id)
    )
    |> assign(:own_factor?, TwoFactor.code_required?(admin.id))
    |> assign(:mode, TwoFactor.mode())
    |> assign(:lock_minutes, TwoFactor.lock_minutes())
    |> put_meta(:title, dgettext("two_factor", "Reset two-factor sign-in"))
    |> render("show.html")
  end
end
