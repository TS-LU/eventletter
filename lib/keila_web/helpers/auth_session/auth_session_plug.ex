defmodule KeilaWeb.AuthSession.Plug do
  alias Keila.Accounts
  alias Keila.Auth
  import Plug.Conn

  @spec init(any) :: list()
  def init(_), do: []

  @spec call(Plug.Conn.t(), any) :: Plug.Conn.t()
  def call(conn, _) do
    with session_token when is_binary(session_token) <- get_session(conn, :token),
         token = %Auth.Token{} <- find_token(conn, session_token),
         user = %Auth.User{} <- Auth.get_user(token.user_id),
         account <- Accounts.get_user_account(user.id) do
      is_admin? = Auth.has_permission?(user.id, Auth.root_group().id, "administer_keila")

      conn
      |> assign(:session_token, KeilaWeb.AuthSession.Lifetime.extend(token))
      |> assign(:current_user, user)
      |> assign(:current_account, account)
      |> assign(:is_admin?, is_admin?)
    else
      {:expired, conn} ->
        conn
        |> assign(:session_expired?, true)
        |> no_user()

      _ ->
        no_user(conn)
    end
  end

  # Eventletter: a session token that no longer works has expired. It is
  # removed from the session, and the sign-in page says why.
  defp find_token(conn, session_token) do
    case Auth.find_token(session_token, "web.session") do
      nil -> {:expired, delete_session(conn, :token)}
      token -> token
    end
  end

  defp no_user(conn) do
    conn
    |> assign(:current_user, nil)
    |> assign(:current_account, nil)
    |> assign(:is_admin?, false)
  end
end
