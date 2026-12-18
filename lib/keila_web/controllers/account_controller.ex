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
    with :ok <- KeilaWeb.StepUp.confirm(user, user_params),
         {:ok, user} <- Auth.update_user_password(user.id, params) do
      Keila.TwoFactor.NoticeWorker.enqueue(user.id, :password_changed)

      # Open pages of other sessions stop at once
      KeilaWeb.LiveAuth.recheck(user.id)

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
