defmodule KeilaWeb.Mcp.OauthController do
  @moduledoc """
  The parts of the sign-in that a program calls (ADR 0042): where to sign in
  (RFC 9728 and RFC 8414) and the exchange of codes and tokens. The page on
  which a person agrees is in `KeilaWeb.McpConnectionController`.
  """
  use KeilaWeb, :controller
  alias Keila.InstanceKeys.RateWindow
  alias Keila.Mcp
  alias Keila.Mcp.Connections
  alias KeilaWeb.LoginBrake

  @scope "read"

  # Providers share addresses between their customers, hence more than for keys
  @failures 100
  @failure_window 600

  plug :require_enabled

  @doc "The only scope: what the tools read. The role of the person limits it further."
  def scope, do: @scope

  @doc "The address of this instance as the one that issues tokens."
  def issuer, do: KeilaWeb.Endpoint.url()

  @doc "The address of the interface, for which all tokens are issued."
  def resource_url, do: issuer() <> "/mcp"

  def resource_metadata_url, do: issuer() <> "/.well-known/oauth-protected-resource/mcp"

  def resource(conn, _params) do
    json(conn, %{
      "resource" => resource_url(),
      "resource_name" => "EventLetter",
      "authorization_servers" => [issuer()],
      "scopes_supported" => [@scope],
      "bearer_methods_supported" => ["header"]
    })
  end

  def server(conn, _params) do
    json(conn, %{
      "issuer" => issuer(),
      "authorization_endpoint" => issuer() <> "/oauth/authorize",
      "token_endpoint" => issuer() <> "/oauth/token",
      "scopes_supported" => [@scope],
      "response_types_supported" => ["code"],
      "response_modes_supported" => ["query"],
      "grant_types_supported" => ["authorization_code", "refresh_token"],
      "token_endpoint_auth_methods_supported" => ["none"],
      "code_challenge_methods_supported" => ["S256"],
      "authorization_response_iss_parameter_supported" => true,
      "client_id_metadata_document_supported" => true
    })
  end

  def token(conn, _params) do
    conn = put_resp_header(conn, "cache-control", "no-store")
    # Only from the body: an address ends up in logs
    params = conn.body_params

    cond do
      Enum.any?(params, fn {_name, value} -> not is_binary(value) end) ->
        refuse(conn, "invalid_request")

      params["resource"] not in [nil, resource_url()] ->
        refuse(conn, "invalid_target")

      true ->
        case tokens(params) do
          {:ok, tokens} ->
            json(conn, %{
              "access_token" => tokens.access,
              "token_type" => "Bearer",
              "expires_in" => tokens.expires_in,
              "refresh_token" => tokens.refresh,
              "scope" => @scope
            })

          :error ->
            refuse_grant(conn)

          {:error, error} ->
            refuse(conn, error)
        end
    end
  end

  defp tokens(%{"grant_type" => "authorization_code", "code" => code} = params) do
    Connections.exchange(code, %{
      client_id: params["client_id"],
      redirect_uri: params["redirect_uri"],
      code_verifier: params["code_verifier"]
    })
  end

  defp tokens(%{"grant_type" => "refresh_token", "refresh_token" => token} = params),
    do: Connections.refresh(token, params["client_id"])

  defp tokens(%{"grant_type" => type}) when type in ["authorization_code", "refresh_token"],
    do: {:error, "invalid_request"}

  defp tokens(%{"grant_type" => _type}), do: {:error, "unsupported_grant_type"}
  defp tokens(_params), do: {:error, "invalid_request"}

  # Only wrong codes and tokens are slowed down, a valid one always works
  defp refuse_grant(conn) do
    ip = LoginBrake.client_ip(conn) || LoginBrake.remote_address(conn)

    if RateWindow.hit({:mcp_grant_refused, LoginBrake.network(ip)}, @failure_window) > @failures do
      conn
      |> put_resp_header("retry-after", to_string(RateWindow.retry_after(@failure_window)))
      |> put_status(429)
      |> json(%{"error" => "temporarily_unavailable"})
    else
      refuse(conn, "invalid_grant")
    end
  end

  defp refuse(conn, error), do: conn |> put_status(400) |> json(%{"error" => error})

  defp require_enabled(conn, _opts) do
    if Mcp.enabled?(),
      do: conn,
      else: conn |> put_status(404) |> json(%{"error" => "not_found"}) |> halt()
  end
end
