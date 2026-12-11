defmodule KeilaWeb.TwoFactorController do
  @moduledoc """
  Two-factor sign-in (ADR 0013): the code step after the password and the
  setup in the account settings.

  After a correct password, `start_code_step/2` stores a short-lived
  `auth.two_factor` token in the session instead of starting the session.
  The `web.session` starts only after a valid code.
  """
  use KeilaWeb, :controller
  alias Keila.{Auth, TwoFactor}
  alias Keila.TwoFactor.NoticeWorker

  @session_key :two_factor_token
  @code_step_minutes 5

  # Code step at sign-in

  @doc """
  Called by `KeilaWeb.AuthController` after a correct password when the
  user has a second factor, or when `TWO_FACTOR=required` and the user still
  has to set one up. Starts no session.
  """
  @spec start_code_step(Plug.Conn.t(), Auth.User.t()) :: Plug.Conn.t()
  def start_code_step(conn, user) do
    expires_at =
      DateTime.utc_now()
      |> DateTime.add(@code_step_minutes * 60, :second)
      |> DateTime.truncate(:second)

    {:ok, token} =
      Auth.create_token(%{scope: "auth.two_factor", user_id: user.id, expires_at: expires_at})

    conn
    |> clear_session()
    |> configure_session(renew: true)
    |> put_session(@session_key, token.key)
    |> redirect(to: Routes.two_factor_path(conn, :code))
  end

  @spec code(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def code(conn, _params) do
    with %Auth.Token{} = token <- code_step_token(conn) do
      cond do
        TwoFactor.enabled?(token.user_id) -> render_code(conn, 200, nil)
        TwoFactor.mode() == :required -> render_required_setup(conn, 200, token.user_id, nil)
        true -> back_to_login(conn)
      end
    else
      _ -> back_to_login(conn)
    end
  end

  @doc """
  Setup at sign-in when `TWO_FACTOR=required` and the user has no second
  factor yet. The session starts after the setup is confirmed.
  """
  @spec post_required_setup(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_required_setup(conn, params) do
    code = get_in(params, ["two_factor", "code"]) || ""

    with %Auth.Token{} = token <- code_step_token(conn),
         :required <- TwoFactor.mode(),
         {:ok, codes} <- TwoFactor.confirm_setup(token.user_id, code) do
      Auth.find_and_delete_token(get_session(conn, @session_key), "auth.two_factor")
      NoticeWorker.enqueue(token.user_id, :enabled)

      conn
      |> start_auth_session(token.user_id)
      |> render_recovery_codes(codes, Routes.project_path(conn, :index))
    else
      {:error, error} when error in [:invalid_code, :locked] ->
        token = code_step_token(conn)
        render_required_setup(conn, 400, token.user_id, error)

      _ ->
        back_to_login(conn)
    end
  end

  defp render_required_setup(conn, status, user_id, error) do
    secret =
      case TwoFactor.pending_secret(user_id) do
        nil ->
          {:ok, secret} = TwoFactor.start_setup(user_id)
          secret

        secret ->
          secret
      end

    user = Auth.get_user(user_id)

    conn
    |> assign(:intro, :required)
    |> assign(:action, Routes.two_factor_path(conn, :post_required_setup))
    |> assign(:cancel_path, Routes.auth_path(conn, :login))
    |> render_setup(status, user, secret, error)
  end

  @spec post_code(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_code(conn, params) do
    input = get_in(params, ["two_factor", "code"]) || ""

    with %Auth.Token{} = token <- code_step_token(conn),
         {:ok, kind} <- TwoFactor.verify(token.user_id, input) do
      Auth.find_and_delete_token(get_session(conn, @session_key), "auth.two_factor")
      if kind == :recovery_code, do: NoticeWorker.enqueue(token.user_id, :recovery_code_used)

      conn
      |> start_auth_session(token.user_id)
      |> redirect(to: Routes.project_path(conn, :index))
    else
      nil -> back_to_login(conn)
      {:error, :not_enabled} -> back_to_login(conn)
      {:error, :locked} -> render_code(conn, 429, :locked)
      {:error, :invalid_code} -> render_code(conn, 400, :invalid_code)
    end
  end

  defp code_step_token(conn) do
    case get_session(conn, @session_key) do
      key when is_binary(key) -> Auth.find_token(key, "auth.two_factor")
      _ -> nil
    end
  end

  defp back_to_login(conn) do
    conn
    |> delete_session(@session_key)
    |> put_flash(:info, dgettext("two_factor", "Please sign in again."))
    |> redirect(to: Routes.auth_path(conn, :login))
  end

  defp render_code(conn, status, error) do
    conn
    |> put_status(status)
    |> assign(:error, error)
    |> assign(:lock_minutes, TwoFactor.lock_minutes())
    |> put_meta(:title, dgettext("two_factor", "Sign-in code"))
    |> render("code.html")
  end

  # Account settings

  @spec show(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def show(conn, _params), do: render_show(conn, 200, nil)

  # With TWO_FACTOR=off nothing can be changed; with TWO_FACTOR=required the
  # second factor cannot be turned off.
  plug :check_mode
       when action in [:post_setup, :post_confirm, :post_recovery_codes, :post_disable]

  defp check_mode(conn, _) do
    case {TwoFactor.mode(), action_name(conn)} do
      {:off, _} ->
        conn |> redirect(to: Routes.two_factor_path(conn, :show)) |> halt()

      {:required, :post_disable} ->
        conn |> redirect(to: Routes.two_factor_path(conn, :show)) |> halt()

      _ ->
        conn
    end
  end

  @spec post_setup(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_setup(conn, params) do
    user = conn.assigns.current_user

    with :ok <- check_password(user, params),
         {:ok, secret} <- TwoFactor.start_setup(user.id) do
      render_account_setup(conn, 200, secret, nil)
    else
      {:error, :wrong_password} -> render_show(conn, 400, :wrong_password)
      {:error, :already_enabled} -> redirect(conn, to: Routes.two_factor_path(conn, :show))
    end
  end

  @spec post_confirm(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_confirm(conn, params) do
    user = conn.assigns.current_user
    code = get_in(params, ["two_factor", "code"]) || ""

    case TwoFactor.confirm_setup(user.id, code) do
      {:ok, codes} ->
        NoticeWorker.enqueue(user.id, :enabled)

        conn
        |> put_flash(:info, dgettext("two_factor", "Two-factor sign-in is now on."))
        |> render_recovery_codes(codes, Routes.two_factor_path(conn, :show))

      {:error, :no_setup} ->
        redirect(conn, to: Routes.two_factor_path(conn, :show))

      {:error, error} ->
        case TwoFactor.pending_secret(user.id) do
          nil -> redirect(conn, to: Routes.two_factor_path(conn, :show))
          secret -> render_account_setup(conn, 400, secret, error)
        end
    end
  end

  @spec post_disable(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_disable(conn, params) do
    user = conn.assigns.current_user

    with :ok <- check_password(user, params),
         {:ok, _kind} <- TwoFactor.verify(user.id, get_in(params, ["two_factor", "code"]) || "") do
      TwoFactor.disable(user.id)
      NoticeWorker.enqueue(user.id, :disabled)

      conn
      |> put_flash(:info, dgettext("two_factor", "Two-factor sign-in is now off."))
      |> redirect(to: Routes.two_factor_path(conn, :show))
    else
      {:error, error} -> render_show(conn, 400, error)
    end
  end

  @spec post_recovery_codes(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_recovery_codes(conn, params) do
    user = conn.assigns.current_user

    with :ok <- check_password(user, params),
         {:ok, _kind} <- TwoFactor.verify(user.id, get_in(params, ["two_factor", "code"]) || ""),
         {:ok, codes} <- TwoFactor.regenerate_recovery_codes(user.id) do
      render_recovery_codes(conn, codes, Routes.two_factor_path(conn, :show))
    else
      {:error, error} -> render_show(conn, 400, error)
    end
  end

  defp check_password(user, params) do
    password = get_in(params, ["two_factor", "password"]) || ""

    case Auth.find_user_by_credentials(%{"email" => user.email, "password" => password}) do
      {:ok, %Auth.User{id: id}} when id == user.id -> :ok
      _ -> {:error, :wrong_password}
    end
  end

  defp render_show(conn, status, error) do
    user_id = conn.assigns.current_user.id
    enabled? = TwoFactor.enabled?(user_id)

    conn
    |> put_status(status)
    |> assign(:enabled?, enabled?)
    |> assign(:mode, TwoFactor.mode())
    |> assign(:codes_left, if(enabled?, do: TwoFactor.recovery_codes_left(user_id), else: 0))
    |> assign(:error, error)
    |> assign(:lock_minutes, TwoFactor.lock_minutes())
    |> put_meta(:title, dgettext("two_factor", "Two-factor sign-in"))
    |> render("show.html")
  end

  defp render_account_setup(conn, status, secret, error) do
    conn
    |> assign(:intro, :account)
    |> assign(:action, Routes.two_factor_path(conn, :post_confirm))
    |> assign(:cancel_path, Routes.two_factor_path(conn, :show))
    |> render_setup(status, conn.assigns.current_user, secret, error)
  end

  defp render_setup(conn, status, user, secret, error) do
    uri = TwoFactor.otpauth_uri(user, secret)

    conn
    |> put_status(status)
    |> put_resp_header("cache-control", "no-store")
    |> assign(:qr_svg, TwoFactor.qr_svg(uri))
    |> assign(:secret, TwoFactor.format_secret(secret))
    |> assign(:error, error)
    |> assign(:lock_minutes, TwoFactor.lock_minutes())
    |> put_meta(:title, dgettext("two_factor", "Set up two-factor sign-in"))
    |> render("setup.html")
  end

  defp render_recovery_codes(conn, codes, continue_path) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> assign(:codes, codes)
    |> assign(:continue_path, continue_path)
    |> put_meta(:title, dgettext("two_factor", "Recovery codes"))
    |> render("recovery_codes.html")
  end
end
