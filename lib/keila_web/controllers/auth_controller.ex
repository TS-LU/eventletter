defmodule KeilaWeb.AuthController do
  use KeilaWeb, :controller
  alias Keila.Auth
  require Keila

  # Eventletter: the pages of this controller use the layout with the brand panel
  plug :put_auth_shell

  @spec register(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def register(conn, _params) do
    if Application.get_env(:keila, :registration_disabled, false) do
      render(conn, "registration_disabled.html")
    else
      render_register(conn, user_changeset())
    end
  end

  @spec post_register(Plug.Conn.t(), map) :: Plug.Conn.t()
  def post_register(conn, params) do
    if Application.get_env(:keila, :registration_disabled, false) do
      render(conn, "registration_disabled.html")
    else
      do_post_register(conn, params)
    end
  end

  defp do_post_register(conn, params = %{"user" => user_params}) do
    terms = Keila.Notices.terms()

    # Eventletter: terms of use of the operator, if there is a file (ADR 0033)
    if terms && not terms_acknowledged?(terms, params) do
      conn
      |> assign(:terms_error, true)
      |> render_register(400, Auth.User.creation_changeset(user_params))
    else
      register_user(conn, params, user_params, terms)
    end
  end

  defp do_post_register(conn, _), do: post_register(conn, %{"user" => %{}})

  defp terms_acknowledged?(terms, params) do
    Keila.Notices.valid_acknowledgement?(terms, params["terms_ack"], params["terms_hash"])
  end

  defp register_user(conn, params, user_params, terms) do
    captcha_response = KeilaWeb.Captcha.get_captcha_response(params)

    if captcha_valid?(captcha_response) do
      result =
        Keila.Repo.transact(fn ->
          with {:ok, user} <-
                 Auth.create_user(user_params, url_fn: &Routes.auth_url(conn, :activate, &1)) do
            if terms, do: Keila.Notices.acknowledge(terms, user)
            {:ok, user}
          end
        end)

      case result do
        {:ok, user} ->
          maybe_set_cloud_data(user, params["account"])

          conn
          |> assign(:user, user)
          |> put_meta(:title, dgettext("auth", "Sign up successful"))
          |> render("register_success.html")

        {:error, changeset} ->
          conn
          |> render_register(400, changeset)
      end
    else
      {:error, changeset} =
        user_params
        |> Auth.User.creation_changeset()
        |> Ecto.Changeset.add_error(:captcha, dgettext("auth", "Please complete the captcha."))
        |> Ecto.Changeset.apply_action(:insert)

      conn
      |> render_register(400, changeset)
    end
  end

  defp render_register(conn, status \\ 200, changeset) do
    conn
    |> put_status(status)
    |> assign(:changeset, changeset)
    |> assign(:terms, Keila.Notices.terms())
    |> put_meta(:title, dgettext("auth", "Sign up"))
    |> render("register.html")
  end

  Keila.if_cloud do
    defp maybe_set_cloud_data(user, params) when is_map(params) do
      account = Keila.Accounts.get_user_account(user.id)
      KeilaCloud.Accounts.update_account_cloud_data(account.id, params)
    end
  end

  defp maybe_set_cloud_data(_user, _params), do: :ok

  @spec activate(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def activate(conn, %{"token" => token}) do
    case Auth.activate_user_from_token(token) do
      {:ok, _user} ->
        # TODO Login
        conn
        |> put_meta(:title, dgettext("auth", "Activation successful"))
        |> render("activate_success.html")

      :error ->
        conn
        |> render_404()
    end
  end

  @spec activate_required(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def activate_required(conn, _) do
    conn
    |> put_meta(:title, dgettext("auth", "Activation required"))
    |> render("activate_required.html")
  end

  @spec post_activate_resend(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_activate_resend(conn, _) do
    user = conn.assigns.current_user

    if not is_nil(user) and user.activated_at == nil do
      Auth.send_activation_link(user.id, &Routes.auth_url(conn, :activate, &1))
      render(conn, "activate_resend_success.html")
    else
      redirect(conn, to: Routes.auth_path(conn, :login))
    end
  end

  @spec reset(Plug.Conn.t(), map) :: Plug.Conn.t()
  def reset(conn, _params) do
    render_reset(conn, user_changeset())
  end

  @spec post_reset(Plug.Conn.t(), map) :: Plug.Conn.t()
  def post_reset(conn, params = %{"user" => user_params}) do
    changeset =
      %Auth.User{}
      |> Ecto.Changeset.cast(user_params, [:email])
      |> Ecto.Changeset.validate_required([:email])
      |> validate_captcha(params)

    case Ecto.Changeset.apply_action(changeset, :insert) do
      {:ok, %{email: email}} ->
        user = Auth.find_user_by_email(email)

        # Eventletter: brake for repeated reset requests (ADR 0013); the page
        # below looks the same, so a lock tells nothing about the address
        if KeilaWeb.LoginBrake.reset(conn, email) == :ok and not is_nil(user) do
          Auth.send_password_reset_link(
            user.id,
            &Routes.auth_url(conn, :reset_change_password, &1)
          )
        end

        conn
        |> assign(:email, email)
        |> put_meta(:title, dgettext("auth", "Password reset"))
        |> render("reset_success.html")

      {:error, changeset} ->
        render_reset(conn, 400, changeset)
    end
  end

  def post_reset(conn, _), do: post_reset(conn, %{"user" => %{}})

  defp validate_captcha(%{valid?: true} = changeset, params) do
    captcha_response = KeilaWeb.Captcha.get_captcha_response(params)

    if captcha_valid?(captcha_response) do
      changeset
    else
      changeset
      |> Ecto.Changeset.add_error(:captcha, dgettext("auth", "Please complete the captcha."))
    end
  end

  defp validate_captcha(changeset, _params), do: changeset

  defp render_reset(conn, status \\ 200, changeset) do
    conn
    |> put_status(status)
    |> assign(:changeset, changeset)
    |> put_meta(:title, dgettext("auth", "Password reset"))
    |> render("reset.html")
  end

  @spec reset_change_password(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def reset_change_password(conn, %{"token" => token_key}) do
    case Auth.find_token(token_key, "auth.reset") do
      nil -> render_404(conn)
      _token -> render_reset_change_password(conn, token_key, user_changeset())
    end
  end

  @spec post_reset_change_password(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_reset_change_password(conn, %{"token" => token_key, "user" => params}) do
    # Eventletter: one password change for one link
    with {:ok, user} <- Auth.reset_password(token_key, params) do
      # Eventletter: open pages of the old sessions stop at once
      KeilaWeb.LiveAuth.recheck(user.id)

      conn
      # Eventletter: passkeys that still sign in without the password (ADR 0039)
      |> KeilaWeb.PasskeySignIn.start_review(user.id)
      |> put_meta(:title, dgettext("auth", "Password reset successful"))
      |> render("reset_change_password_success.html")
    else
      {:error, changeset} -> render_reset_change_password(conn, 400, token_key, changeset)
      _ -> render_404(conn)
    end
  end

  defp render_reset_change_password(conn, status \\ 200, token_key, changeset) do
    conn
    |> put_status(status)
    |> assign(:changeset, changeset)
    |> assign(:token, token_key)
    |> put_meta(:title, dgettext("auth", "Password reset"))
    |> render("reset_change_password.html")
  end

  @spec login(Plug.Conn.t(), any) :: Plug.Conn.t()
  def login(conn, params) do
    # Eventletter: the sign-in form was open for too long (`KeilaWeb.LoginCsrfPlug`)
    conn =
      if params["expired"] == "1",
        do:
          put_flash(
            conn,
            :error,
            dgettext("eventletter", "Your session expired. Please sign in again.")
          ),
        else: conn

    render_login(conn, user_changeset())
  end

  @spec post_login(Plug.Conn.t(), any) :: Plug.Conn.t()
  def post_login(conn, %{"user" => params}) do
    # Eventletter: brake for wrong passwords (ADR 0013)
    case KeilaWeb.LoginBrake.sign_in(conn, params) do
      {:ok, user} ->
        do_login(conn, user, remember?(params))

      {:locked, minutes} ->
        conn
        |> put_flash(:error, KeilaWeb.LoginBrake.message(minutes))
        |> assign(:remember, remember?(params))
        |> render_login(429, user_changeset())

      {:error, changeset} ->
        conn
        |> assign(:remember, remember?(params))
        |> render_login(400, changeset)
    end
  end

  def post_login(conn, _), do: post_login(conn, %{"user" => %{}})

  # Eventletter: "Stay signed in on this device", checked by default, except
  # in the demo, which visitors often open on a device that is not theirs
  defp remember?(params), do: Map.get(params, "remember", "true") == "true"

  defp render_login(conn, status \\ 200, changeset) do
    conn
    |> assign(
      :remember,
      Map.get_lazy(conn.assigns, :remember, fn -> not Keila.Demo.enabled?() end)
    )
    |> put_status(status)
    |> assign(:changeset, changeset)
    |> assign(:prefill, demo_prefill())
    |> put_meta(:title, dgettext("auth", "Sign in"))
    |> render("login.html")
  end

  # Eventletter: the demo fills in its public login, one click signs in (ADR 0021)
  defp demo_prefill do
    case Keila.Demo.enabled?() && Keila.Demo.login() do
      {email, password} -> {[value: email], [value: password]}
      _ -> {[], []}
    end
  end

  defp do_login(conn, user, remember?) do
    # Eventletter: ask for the second factor before the session starts (ADR 0013)
    if Keila.TwoFactor.sign_in_step?(user.id) do
      KeilaWeb.TwoFactorController.start_code_step(conn, user, remember?)
    else
      conn
      |> start_auth_session(user.id, remember: remember?)
      |> redirect(to: KeilaWeb.Router.Helpers.project_path(conn, :index))
    end
  end

  @spec logout(Plug.Conn.t(), map) :: Plug.Conn.t()
  def logout(conn, _params) do
    conn
    |> end_auth_session()
    |> redirect(to: Routes.auth_path(conn, :login))
  end

  defp render_404(conn) do
    conn
    |> put_status(404)
    |> put_meta(:title, dgettext("auth", "Not found"))
    |> render("404.html")
  end

  defp user_changeset() do
    Ecto.Changeset.change(%Auth.User{})
  end

  defp put_auth_shell(conn, _opts), do: assign(conn, :auth_shell, true)
end
