defmodule KeilaWeb.AccountController do
  use KeilaWeb, :controller
  import Ecto.Changeset
  alias Keila.{Auth, Accounts}

  @spec edit(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def edit(conn, _) do
    render_edit(conn, change(conn.assigns.current_user))
  end

  @spec post_edit(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def post_edit(conn, %{"user" => %{"password" => password} = user_params}) do
    params = %{password: password}
    user = conn.assigns.current_user

    # Eventletter: a new password needs the current password and, with
    # two-factor sign-in, a code, so a taken-over session cannot lock out
    # the user.
    with :ok <- check_reauthentication(user, user_params),
         {:ok, user} <- Auth.update_user_password(user.id, params) do
      Keila.TwoFactor.NoticeWorker.enqueue(user.id, :password_changed)

      conn
      |> start_auth_session(user.id,
        remember: KeilaWeb.AuthSession.Lifetime.remember?(conn.assigns[:session_token])
      )
      |> put_flash(:info, dgettext("auth", "New password saved."))
      |> redirect(to: Routes.account_path(conn, :edit))
    else
      {:error, %Ecto.Changeset{} = changeset} ->
        render_edit(conn, changeset)

      {:error, field, message} ->
        changeset =
          user
          |> change()
          |> add_error(field, message)
          |> Map.put(:action, :update)

        conn
        |> put_status(400)
        |> render_edit(changeset)
    end
  end

  def post_edit(conn, %{"user" => %{"locale" => locale}}) do
    case Auth.set_user_locale(conn.assigns.current_user.id, locale) do
      {:ok, _user} ->
        conn
        |> redirect(to: Routes.account_path(conn, :edit))

      {:error, changeset} ->
        render_edit(conn, changeset)
    end
  end

  # Eventletter: see post_edit/2
  defp check_reauthentication(user, params) do
    credentials = %{"email" => user.email, "password" => params["current_password"] || ""}

    with {:ok, %Auth.User{id: id}} when id == user.id <-
           Auth.find_user_by_credentials(credentials),
         :ok <- check_code(user, params["code"]) do
      :ok
    else
      {:error, :code, message} ->
        {:error, :code, message}

      _ ->
        {:error, :current_password, dgettext("two_factor", "The password is not correct.")}
    end
  end

  defp check_code(user, code) do
    if Keila.TwoFactor.code_required?(user.id) do
      case Keila.TwoFactor.verify(user.id, code || "") do
        {:ok, _kind} ->
          :ok

        {:error, :locked} ->
          {:error, :code,
           dgettext(
             "two_factor",
             "Too many wrong codes. Please wait %{minutes} minutes before you try again.",
             minutes: Keila.TwoFactor.lock_minutes()
           )}

        {:error, _} ->
          {:error, :code, dgettext("two_factor", "The code is not correct or was already used.")}
      end
    else
      :ok
    end
  end

  defp render_edit(conn, changeset) do
    account = Accounts.get_user_account(conn.assigns.current_user.id)
    credits = if account, do: Accounts.get_credits(account.id)

    conn
    |> put_meta(:title, dgettext("auth", "Manage Account"))
    |> assign(:changeset, changeset)
    |> assign(:account, account)
    |> assign(:credits, credits)
    |> render("edit.html")
  end
end
