defmodule Keila.Mcp.Connections do
  @moduledoc """
  Access for an AI assistant with the rights of a person (ADR 0042).

  A connection belongs to one person, one project and one client. The client
  gets a code, exchanges it once for an access token and a refresh token, and
  replaces both with the refresh token. All of them are stored as hashes, like
  every token of `Keila.Auth.Token`.

  Whether the person is still a member of the project, and with which role, is
  looked up at every use.
  """
  use Keila.Repo
  require Logger
  alias Keila.{Auth, Projects, Roles}
  alias Keila.Auth.Token
  alias Keila.Mcp.Connection

  @code_seconds 120
  @access_seconds 3600
  @idle_days 30
  # A client that sends the same refresh token twice at once is not an attack
  @reuse_seconds 30
  @scopes ["mcp.code", "mcp.access", "mcp.refresh"]

  @type tokens :: %{access: String.t(), refresh: String.t(), expires_in: pos_integer()}

  @doc """
  Creates a connection and returns the code for the client. `request` holds
  `:client_id`, `:client_name`, `:redirect_uri` and `:code_challenge`.
  """
  @spec grant(Auth.User.id(), Projects.Project.id(), map()) ::
          {:ok, String.t()} | {:error, :not_a_member}
  def grant(user_id, project_id, request) do
    if Projects.get_user_project(user_id, project_id) do
      Repo.transaction(fn ->
        connection =
          Repo.insert!(%Connection{
            user_id: user_id,
            project_id: project_id,
            client_id: request.client_id,
            client_name: request.client_name,
            # Until the code is exchanged
            expires_at: from_now(@code_seconds)
          })

        create_token("mcp.code", connection, @code_seconds, %{
          "redirect_uri" => request.redirect_uri,
          "code_challenge" => request.code_challenge
        })
      end)
    else
      {:error, :not_a_member}
    end
  end

  @doc """
  Exchanges a code for tokens. A second use of a code ends the connection,
  because then somebody else had it too.
  """
  @spec exchange(String.t(), %{
          client_id: String.t() | nil,
          redirect_uri: String.t() | nil,
          code_verifier: String.t() | nil
        }) :: {:ok, tokens()} | :error
  def exchange(code, params) do
    use_once("mcp.code", code, params.client_id, fn token ->
      token.data["redirect_uri"] == params.redirect_uri and
        challenge_met?(token.data["code_challenge"], params.code_verifier)
    end)
  end

  @doc """
  Replaces the tokens of a connection. A refresh token works once. If it comes
  back later, the connection ends.
  """
  @spec refresh(String.t(), String.t() | nil) :: {:ok, tokens()} | :error
  def refresh(refresh_token, client_id),
    do: use_once("mcp.refresh", refresh_token, client_id, fn _token -> true end)

  defp use_once(scope, key, client_id, valid?) when is_binary(key) do
    {:ok, result} =
      Repo.transaction(fn ->
        with %Token{} = token <-
               key |> Token.find_token_query(scope) |> lock("FOR UPDATE") |> Repo.one(),
             %Connection{client_id: ^client_id} = connection <- connection(token),
             true <- valid?.(token) do
          cond do
            token.data["used_at"] -> reused(token, connection)
            is_nil(access(connection)) -> :error
            true -> replace(token, connection)
          end
        else
          _ -> :error
        end
      end)

    result
  end

  defp use_once(_scope, _key, _client_id, _valid?), do: :error

  defp reused(token, connection) do
    if token.scope == "mcp.code" or
         System.system_time(:second) - token.data["used_at"] > @reuse_seconds do
      Logger.warning("MCP connection=#{connection.id} ended: a token was used twice")
      delete(connection)
    end

    :error
  end

  defp replace(token, connection) do
    data = Map.put(token.data, "used_at", System.system_time(:second))
    token |> Ecto.Changeset.change(data: data) |> Repo.update!()

    connection
    |> Ecto.Changeset.change(
      last_used_at: DateTime.utc_now(:second),
      expires_at: from_now(@idle_days * 86_400)
    )
    |> Repo.update!()

    {:ok,
     %{
       access: create_token("mcp.access", connection, @access_seconds),
       refresh: create_token("mcp.refresh", connection, @idle_days * 86_400),
       expires_in: @access_seconds
     }}
  end

  defp create_token(scope, connection, seconds, data \\ %{}) do
    {:ok, token} =
      Auth.create_token(%{
        scope: scope,
        user_id: connection.user_id,
        data: Map.put(data, "connection_id", connection.id),
        expires_at: from_now(seconds)
      })

    token.key
  end

  defp challenge_met?(challenge, verifier) when is_binary(verifier) do
    # Length and letters of RFC 7636
    verifier =~ ~r/\A[A-Za-z0-9\-._~]{43,128}\z/ and
      Plug.Crypto.secure_compare(
        :sha256 |> :crypto.hash(verifier) |> Base.url_encode64(padding: false),
        challenge
      )
  end

  defp challenge_met?(_challenge, _verifier), do: false

  @doc """
  The connection, project and role behind an access token. `:expired` means
  that the token was valid once.
  """
  @spec find(String.t()) ::
          {:ok, Connection.t(), Projects.Project.t(), Roles.role()} | :expired | :error
  def find(access_token) do
    with %Token{} = token <- Auth.find_token(access_token, "mcp.access"),
         %Connection{} = connection <- connection(token),
         {project, role} <- access(connection) do
      {:ok, connection, project, role}
    else
      nil -> if known?(access_token), do: :expired, else: :error
    end
  end

  defp known?(key) do
    case Base.url_decode64(key, padding: false) do
      {:ok, bytes} ->
        hash = :crypto.hash(:sha256, bytes)
        Repo.exists?(from(t in Token, where: t.scope == "mcp.access" and t.stored_key == ^hash))

      :error ->
        false
    end
  end

  defp connection(%Token{data: %{"connection_id" => id}}) do
    from(c in Connection, where: c.id == ^id and c.expires_at >= fragment("NOW()"))
    |> Repo.one()
  end

  defp access(%Connection{project_id: project_id, user_id: user_id}) do
    with %Projects.Project{} = project <- Projects.get_user_project(user_id, project_id),
         do: {project, Roles.role(project_id, user_id)}
  end

  @doc "The connections of a person, the newest first."
  @spec list_for_user(Auth.User.id()) :: [Connection.t()]
  def list_for_user(user_id), do: list(from(c in Connection, where: c.user_id == ^user_id))

  @doc "The connections of all members to a project, the newest first."
  @spec list_for_project(Projects.Project.id()) :: [Connection.t()]
  def list_for_project(project_id),
    do: list(from(c in Connection, where: c.project_id == ^project_id))

  # Without connections whose code was never exchanged
  defp list(query) do
    query
    |> where([c], c.expires_at >= fragment("NOW()") and not is_nil(c.last_used_at))
    |> order_by([c], desc: c.inserted_at, desc: c.id)
    |> preload([:user, :project])
    |> Repo.all()
  end

  @doc "Ends a connection of a person."
  @spec revoke_for_user(Auth.User.id(), String.t()) :: :ok
  def revoke_for_user(user_id, id),
    do: revoke(id, from(c in Connection, where: c.user_id == ^user_id))

  @doc "Ends a connection to a project."
  @spec revoke_for_project(Projects.Project.id(), String.t()) :: :ok
  def revoke_for_project(project_id, id),
    do: revoke(id, from(c in Connection, where: c.project_id == ^project_id))

  defp revoke(id, query) do
    with {:ok, _} <- Connection.Id.dump(id),
         %Connection{} = connection <- query |> where([c], c.id == ^id) |> Repo.one() do
      delete(connection)
    end

    :ok
  end

  @doc "Ends all connections of a person."
  @spec revoke_all(Auth.User.id()) :: :ok
  def revoke_all(user_id) do
    # Tokens first, in the order in which `use_once/4` locks: the other way
    # round, a refresh at the same moment could abort a change of the password.
    user_id |> Token.by_user_and_scopes_query(@scopes) |> Repo.delete_all()
    Repo.delete_all(from(c in Connection, where: c.user_id == ^user_id))
    :ok
  end

  defp delete(connection) do
    connection.user_id
    |> Token.by_user_and_scopes_query(@scopes)
    |> where([t], fragment("?->>'connection_id'", t.data) == ^connection.id)
    |> Repo.delete_all()

    Repo.delete_all(from(c in Connection, where: c.id == ^connection.id))
  end

  @doc """
  Removes what has ended. Expired access tokens are kept for a week, so that a
  client that was away learns that it has to refresh.
  """
  @spec purge() :: :ok
  def purge do
    week_ago = from_now(-7 * 86_400)
    Repo.delete_all(from(t in Token, where: t.scope in @scopes and t.expires_at < ^week_ago))
    Repo.delete_all(from(c in Connection, where: c.expires_at < ^DateTime.utc_now()))
    :ok
  end

  defp from_now(seconds), do: DateTime.utc_now(:second) |> DateTime.add(seconds, :second)
end
