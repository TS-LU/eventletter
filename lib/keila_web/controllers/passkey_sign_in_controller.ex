defmodule KeilaWeb.PasskeySignInController do
  @moduledoc """
  Sign-in with a passkey alone (ADR 0039), for the button on the sign-in
  page. The browser script `js/passkey.js` talks to these JSON actions. The
  checks are in `Keila.TwoFactor.Passkeys`.

  No second step follows: the passkey is only accepted if the device checked
  the person.

  `remove/2` removes a passkey on the page after a password reset and ends the
  sessions of the account.
  """
  use KeilaWeb, :controller
  require Logger
  alias Keila.Repo
  alias Keila.TwoFactor.{NoticeWorker, Passkeys}
  alias KeilaWeb.PasskeySignIn

  @challenge_key :passkey_sign_in

  @spec options(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def options(conn, _params) do
    case Passkeys.sign_in_options(get_session(conn, @challenge_key)) do
      {:ok, %{key: key, options: options}} ->
        conn
        |> put_session(@challenge_key, key)
        |> json_response(200, options)

      {:error, :unavailable} ->
        json_response(conn, 400, %{error: "unavailable"})
    end
  end

  @spec create(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def create(conn, params) do
    case sign_in(conn, params) do
      {:ok, passkey, conn} ->
        Logger.info("Sign-in with a passkey: user #{passkey.user_id}, passkey #{passkey.id}")

        json_response(conn, 200, %{redirect: Routes.project_path(conn, :index)})

      {:error, :locked} ->
        json_response(conn, 429, %{error: "locked"})

      {:error, :second_step_only} ->
        json_response(conn, 400, %{error: "second_step_only"})

      {:error, :expired} ->
        json_response(conn, 400, %{error: "expired"})

      {:error, _invalid_or_unavailable} ->
        json_response(conn, 400, %{error: "invalid"})
    end
  end

  # The session starts while the account is still locked, so that removing the
  # passkey ends this session too (ADR 0039).
  defp sign_in(conn, params) do
    {:ok, result} =
      Repo.transaction(fn ->
        with {:ok, passkey} <- Passkeys.sign_in(get_session(conn, @challenge_key), params) do
          opts = [remember: params["remember"] == true]
          {:ok, passkey, start_auth_session(conn, passkey.user_id, opts)}
        end
      end)

    result
  end

  @doc """
  Removes a passkey on the page after a password reset. Only the browser that
  has set the new password may do this, for a short time.
  """
  @spec remove(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def remove(conn, %{"id" => id}) do
    case PasskeySignIn.review_user(conn) do
      nil ->
        conn
        |> put_flash(
          :info,
          dgettext(
            "passkeys",
            "This list is no longer available. Sign in to manage your passkeys."
          )
        )
        |> redirect(to: Routes.auth_path(conn, :login))

      user_id ->
        notice =
          case Passkeys.remove_after_reset(user_id, id) do
            :ok ->
              KeilaWeb.LiveAuth.recheck(user_id)
              NoticeWorker.enqueue(user_id, :passkey_removed)
              dgettext("passkeys", "The passkey was removed.")

            {:error, :not_found} ->
              dgettext("passkeys", "This passkey does not exist any more.")
          end

        conn
        |> assign(:auth_shell, true)
        |> assign(:review_passkeys, Passkeys.sign_in_passkeys(user_id))
        |> assign(:review_notice, notice)
        |> put_meta(:title, dgettext("auth", "Password reset successful"))
        |> put_view(KeilaWeb.AuthView)
        |> render("reset_change_password_success.html")
    end
  end

  defp json_response(conn, status, body) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(status)
    |> json(body)
  end
end
