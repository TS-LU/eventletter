defmodule KeilaWeb.PasskeyController do
  @moduledoc """
  Passkeys as a further second factor (ADR 0014): the check at the code step
  after the password and the management in the account settings. The browser
  script `js/passkey.js` talks to the JSON actions; the screens are part of
  `KeilaWeb.TwoFactorController`.
  """
  use KeilaWeb, :controller
  alias Keila.{Auth, TwoFactor}
  alias Keila.TwoFactor.{NoticeWorker, Passkeys}

  @session_key :two_factor_token
  @remember_key :two_factor_remember
  @challenge_key :passkey_challenge

  # Check at the code step

  @spec sign_in_options(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def sign_in_options(conn, _params) do
    with %Auth.Token{user_id: user_id} <- code_step_token(conn),
         true <- TwoFactor.mode() != :off,
         {:ok, %{key: key, options: options}} <- Passkeys.authentication_options(user_id) do
      conn
      |> put_session(@challenge_key, key)
      |> json_response(200, options)
    else
      _ -> json_response(conn, 400, %{error: "unavailable"})
    end
  end

  @spec sign_in(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def sign_in(conn, params) do
    case Passkeys.complete_sign_in(
           get_session(conn, @session_key),
           get_session(conn, @challenge_key),
           params
         ) do
      {:ok, user_id, :passkey} ->
        conn
        |> start_auth_session(user_id, remember: get_session(conn, @remember_key) == true)
        |> json_response(200, %{redirect: Routes.project_path(conn, :index)})

      {:error, :locked} ->
        json_response(conn, 429, %{error: "locked"})

      {:error, :invalid_passkey} ->
        json_response(conn, 400, %{error: "invalid"})

      {:error, _expired_or_not_enabled} ->
        json_response(conn, 401, %{error: "expired", redirect: Routes.auth_path(conn, :login)})
    end
  end

  # Account settings

  plug :check_mode when action in [:options, :create, :delete]

  defp check_mode(conn, _) do
    if TwoFactor.mode() == :off do
      case action_name(conn) do
        :delete -> conn |> redirect(to: Routes.two_factor_path(conn, :show)) |> halt()
        _ -> conn |> json_response(400, %{error: "unavailable"}) |> halt()
      end
    else
      conn
    end
  end

  @spec options(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def options(conn, _params) do
    case Passkeys.registration_options(conn.assigns.current_user) do
      {:ok, %{key: key, options: options}} ->
        conn
        |> put_session(@challenge_key, key)
        |> json_response(200, options)

      {:error, reason} ->
        json_response(conn, 400, %{error: Atom.to_string(reason)})
    end
  end

  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, params) do
    user = conn.assigns.current_user

    # Like new recovery codes: the password and a current code (or recovery
    # code), so a stolen password alone cannot add a passkey.
    with :ok <- check_password(user, params["password"]),
         {:ok, _kind} <- verify_code(user, params["code"]),
         {:ok, _passkey} <-
           Passkeys.register(user.id, get_session(conn, @challenge_key), params, params["name"]) do
      NoticeWorker.enqueue(user.id, :passkey_added)

      conn
      |> delete_session(@challenge_key)
      |> put_flash(:info, dgettext("passkeys", "The passkey was added."))
      |> json_response(200, %{redirect: Routes.two_factor_path(conn, :show)})
    else
      {:error, reason} ->
        json_response(conn, error_status(reason), %{error: Atom.to_string(reason)})
    end
  end

  @spec delete(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def delete(conn, %{"id" => id} = params) do
    user = conn.assigns.current_user
    password = get_in(params, ["two_factor", "password"])

    with :ok <- check_password(user, password),
         :ok <- Passkeys.delete(user.id, id) do
      NoticeWorker.enqueue(user.id, :passkey_removed)
      put_flash(conn, :info, dgettext("passkeys", "The passkey was removed."))
    else
      {:error, :wrong_password} ->
        put_flash(conn, :error, dgettext("passkeys", "The password is not correct."))

      {:error, :locked} ->
        put_flash(conn, :error, KeilaWeb.StepUp.locked_message())

      {:error, :not_found} ->
        put_flash(conn, :error, dgettext("passkeys", "This passkey does not exist any more."))
    end
    |> redirect(to: Routes.two_factor_path(conn, :show))
  end

  # Helpers

  defp verify_code(user, code) when is_binary(code), do: TwoFactor.verify(user.id, code)
  defp verify_code(_user, _code), do: {:error, :invalid_code}

  defp error_status(:locked), do: 429
  defp error_status(:wrong_password), do: 400
  defp error_status(:already_registered), do: 409
  defp error_status(_), do: 400

  defp check_password(user, password) when is_binary(password) do
    with :ok <- KeilaWeb.StepUp.attempt(user.id), do: verify_password(user, password)
  end

  defp check_password(_user, _password), do: {:error, :wrong_password}

  defp verify_password(user, password) do
    case Auth.find_user_by_credentials(%{"email" => user.email, "password" => password}) do
      {:ok, %Auth.User{id: id}} when id == user.id -> :ok
      _ -> {:error, :wrong_password}
    end
  end

  defp code_step_token(conn) do
    case get_session(conn, @session_key) do
      key when is_binary(key) -> Auth.find_token(key, "auth.two_factor")
      _ -> nil
    end
  end

  defp json_response(conn, status, body) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(status)
    |> json(body)
  end
end
