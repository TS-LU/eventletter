defmodule KeilaWeb.MaintenancePlug do
  @moduledoc """
  Answers 503 while maintenance is on (ADR 0036). Health checks, the interface
  of the instance and signed-in administrators of the instance pass, and what
  has to work for everyone: unsubscribing (also in one click, a legal duty),
  links in emails, the sign-in and the reset of a password. Static files are
  served before this plug.
  """
  @behaviour Plug
  import Plug.Conn
  alias Keila.Auth
  alias Keila.Operations.Maintenance

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%{path_info: ["health" | _]} = conn, _), do: conn
  def call(%{path_info: ["api", "admin" | _]} = conn, _), do: conn

  def call(conn, _) do
    state = Maintenance.state()

    cond do
      not state.enabled -> conn
      open?(conn.path_info) -> conn
      conn.path_info |> Enum.take(1) == ["api"] -> refuse_api(conn, state)
      administrator?(conn) -> conn
      true -> refuse_page(conn, state)
    end
  end

  defp open?(["auth", page]) when page in ["login", "logout"], do: true
  defp open?(["auth", page | _]) when page in ["two-factor", "passkey", "reset"], do: true
  defp open?(["unsubscribe", _project, _message, _hmac]), do: true
  # Clicks lead on; nothing is counted meanwhile (see `TrackingController`).
  defp open?(["c", _url, _message, _link, _hmac]), do: true
  defp open?(["t", "c", _link, _hmac]), do: true
  defp open?(_), do: false

  defp administrator?(conn) do
    with token when is_binary(token) <- conn |> fetch_session() |> get_session(:token),
         %Auth.Token{user_id: user_id} <- Auth.find_token(token, "web.session") do
      Auth.has_permission?(user_id, Auth.root_group().id, "administer_keila")
    else
      _ -> false
    end
  end

  defp refuse_api(conn, state) do
    conn
    |> retry_after(state)
    |> put_resp_content_type("application/json")
    |> send_resp(
      503,
      Jason.encode!(%{"errors" => [%{"status" => 503, "title" => "maintenance"}]})
    )
    |> halt()
  end

  defp refuse_page(conn, state) do
    conn =
      conn
      |> fetch_session()
      |> fetch_query_params()
      |> KeilaWeb.PutLocalePlug.call([])

    body =
      Phoenix.View.render_to_string(KeilaWeb.MaintenanceView, "page.html",
        message: state.message,
        locale: Gettext.get_locale()
      )

    conn
    |> retry_after(state)
    |> put_resp_content_type("text/html")
    |> send_resp(503, body)
    |> halt()
  end

  defp retry_after(conn, state) do
    conn
    |> put_resp_header("retry-after", Integer.to_string(state.retry_after_seconds))
    |> put_resp_header("cache-control", "no-store")
  end
end
