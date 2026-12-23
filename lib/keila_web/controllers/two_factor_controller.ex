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
  alias Keila.TwoFactor.{NoticeWorker, Passkeys}

  @session_key :two_factor_token
  @setup_key :two_factor_setup
  @remember_key :two_factor_remember
  @code_step_minutes 5

  # The code step comes before the session starts. It uses the language of the
  # account that has just given the right password, like the pages after it.
  plug :put_account_locale when action in [:code, :post_code, :post_required_setup]

  # Code step at sign-in

  @doc """
  Called by `KeilaWeb.AuthController` after a correct password when the
  user has a second factor, or when `TWO_FACTOR=required` and the user still
  has to set one up. Starts no session.
  """
  @spec start_code_step(Plug.Conn.t(), Auth.User.t(), boolean()) :: Plug.Conn.t()
  def start_code_step(conn, user, remember? \\ false) do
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
    |> put_session(@remember_key, remember?)
    |> redirect(to: Routes.two_factor_path(conn, :code))
  end

  @spec code(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def code(conn, _params) do
    with %Auth.Token{} = token <- code_step_token(conn) do
      cond do
        TwoFactor.enabled?(token.user_id) -> render_code(conn, 200, nil, token.user_id)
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
    key = get_session(conn, @session_key)
    setup_id = get_session(conn, @setup_key)

    with %Auth.Token{} = token <- code_step_token(conn),
         :required <- TwoFactor.mode() do
      case TwoFactor.complete_required_setup(key, setup_id, code) do
        {:ok, user_id, codes} ->
          conn
          |> start_auth_session(user_id, remember: get_session(conn, @remember_key) == true)
          |> render_recovery_codes(codes, Routes.project_path(conn, :index))

        {:error, error} when error in [:invalid_code, :locked] ->
          render_required_setup(conn, 400, token.user_id, error)

        {:error, :no_setup} ->
          conn
          |> delete_session(@setup_key)
          |> put_flash(:info, setup_expired_message())
          |> redirect(to: Routes.two_factor_path(conn, :code))

        {:error, :expired} ->
          back_to_login(conn)
      end
    else
      _ -> back_to_login(conn)
    end
  end

  # The secret is shown only to the session that started the setup. Another
  # session, or a reload after the setup expired, gets a new secret.
  defp render_required_setup(conn, status, user_id, error) do
    case TwoFactor.pending_secret(user_id, get_session(conn, @setup_key)) do
      nil ->
        case TwoFactor.start_setup(user_id) do
          {:ok, %{id: setup_id, secret: secret}} ->
            conn
            |> put_session(@setup_key, setup_id)
            |> show_required_setup(status, user_id, secret, error)

          {:error, :already_enabled} ->
            back_to_login(conn)
        end

      secret ->
        show_required_setup(conn, status, user_id, secret, error)
    end
  end

  defp show_required_setup(conn, status, user_id, secret, error) do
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

    # The token is checked, the code verified and the token deleted in one
    # transaction. If the token is gone, no session starts.
    case TwoFactor.complete_sign_in(get_session(conn, @session_key), input) do
      {:ok, user_id, _kind} ->
        conn
        |> start_auth_session(user_id, remember: get_session(conn, @remember_key) == true)
        |> redirect(to: Routes.project_path(conn, :index))

      {:error, :locked} ->
        render_code(conn, 429, :locked, code_step_user_id(conn))

      {:error, :invalid_code} ->
        render_code(conn, 400, :invalid_code, code_step_user_id(conn))

      {:error, _expired_or_not_enabled} ->
        back_to_login(conn)
    end
  end

  defp code_step_token(conn) do
    case get_session(conn, @session_key) do
      key when is_binary(key) -> Auth.find_token(key, "auth.two_factor")
      _ -> nil
    end
  end

  defp put_account_locale(conn, _opts) do
    with %Auth.Token{user_id: user_id} <- code_step_token(conn),
         %Auth.User{locale: locale} when is_binary(locale) <- Auth.get_user(user_id) do
      KeilaWeb.PutLocalePlug.put_locale(locale)
    end

    conn
  end

  defp back_to_login(conn) do
    conn
    |> delete_session(@session_key)
    |> delete_session(@setup_key)
    |> put_flash(:info, dgettext("two_factor", "Please sign in again."))
    |> redirect(to: Routes.auth_path(conn, :login))
  end

  defp code_step_user_id(conn) do
    case code_step_token(conn) do
      %Auth.Token{user_id: user_id} -> user_id
      _ -> nil
    end
  end

  defp render_code(conn, status, error, user_id) do
    conn
    |> put_status(status)
    # Eventletter: the sign-in step uses the layout with the brand panel
    |> assign(:auth_shell, true)
    |> assign(:passkeys?, user_id != nil and Passkeys.count(user_id) > 0)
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
       when action in [
              :post_setup,
              :post_confirm,
              :post_recovery_codes,
              :post_disable,
              :post_replace
            ]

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
         {:ok, %{id: setup_id, secret: secret}} <- TwoFactor.start_setup(user.id) do
      conn
      |> put_session(@setup_key, setup_id)
      |> render_account_setup(200, secret, nil)
    else
      {:error, :wrong_password} -> render_show(conn, 400, :wrong_password)
      {:error, :already_enabled} -> redirect(conn, to: Routes.two_factor_path(conn, :show))
    end
  end

  # Only the session that checked the password and started the setup can
  # confirm it or see the secret again.
  @spec post_confirm(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_confirm(conn, params) do
    user = conn.assigns.current_user
    code = get_in(params, ["two_factor", "code"]) || ""
    setup_id = get_session(conn, @setup_key)

    case TwoFactor.confirm_setup(user.id, setup_id, code) do
      {:ok, codes} ->
        conn
        |> delete_session(@setup_key)
        |> put_flash(:info, dgettext("two_factor", "Two-factor sign-in is now on."))
        |> render_recovery_codes(codes, Routes.two_factor_path(conn, :show))

      {:error, :no_setup} ->
        setup_expired(conn)

      {:error, error} ->
        case TwoFactor.pending_secret(user.id, setup_id) do
          nil -> setup_expired(conn)
          secret -> render_account_setup(conn, 400, secret, error)
        end
    end
  end

  # Replaces the second factor after a lost phone, or when its secret
  # cannot be read any more (for example after SECRET_KEY_BASE was changed).
  # Needs the password and an unused recovery code. Also works with
  # TWO_FACTOR=required, where the second factor cannot be turned off.
  @spec post_replace(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_replace(conn, params) do
    user = conn.assigns.current_user
    code = get_in(params, ["two_factor", "code"]) || ""

    with :ok <- check_password(user, params),
         {:ok, %{id: setup_id, secret: secret}} <-
           TwoFactor.replace_with_recovery_code(user.id, code) do
      conn
      |> end_other_sessions(user)
      |> put_session(@setup_key, setup_id)
      |> render_account_setup(200, secret, nil)
    else
      {:error, error} -> render_show(conn, 400, error)
    end
  end

  # The device that is gone, or whoever else is signed in, must sign in again.
  # The session of this request starts anew.
  defp end_other_sessions(conn, user) do
    remember? = KeilaWeb.AuthSession.Lifetime.remember?(conn.assigns[:session_token])
    Auth.delete_sign_in_tokens(user.id)
    KeilaWeb.LiveAuth.recheck(user.id)
    KeilaWeb.AuthSession.start_auth_session(conn, user.id, remember: remember?)
  end

  defp setup_expired(conn) do
    conn
    |> delete_session(@setup_key)
    |> put_flash(:info, setup_expired_message())
    |> redirect(to: Routes.two_factor_path(conn, :show))
  end

  defp setup_expired_message() do
    dgettext("two_factor", "The setup has expired. Please start it again.")
  end

  @spec post_disable(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_disable(conn, params) do
    user = conn.assigns.current_user

    with :ok <- check_password(user, params),
         {:ok, _kind} <- TwoFactor.verify(user.id, get_in(params, ["two_factor", "code"]) || "") do
      TwoFactor.disable(user.id)
      NoticeWorker.enqueue(user.id, :disabled)

      conn
      |> end_other_sessions(user)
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

    with :ok <- KeilaWeb.StepUp.attempt(user.id) do
      verify_password(user, password)
    end
  end

  defp verify_password(user, password) do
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
    |> assign(:unreadable?, enabled? and TwoFactor.secret_unreadable?(user_id))
    |> assign(:passkeys, if(enabled?, do: Passkeys.list(user_id), else: []))
    |> assign(:max_passkeys, Passkeys.max_passkeys())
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
    |> assign(:pdf_href, KeilaWeb.RecoveryPdf.href(codes, KeilaWeb.Endpoint.url()))
    |> assign(:continue_path, continue_path)
    |> put_meta(:title, dgettext("two_factor", "Recovery codes"))
    |> render("recovery_codes.html")
  end
end
