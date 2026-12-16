defmodule KeilaWeb.TrackingController do
  use KeilaWeb, :controller
  alias Keila.Tracking

  @spec track_open(Conn.t(), map()) :: Conn.t()
  def track_open(conn, %{
        "encoded_url" => encoded_url,
        "message_id" => message_id,
        "hmac" => hmac
      }) do
    case Tracking.track_open_and_get_link(encoded_url, message_id, hmac) do
      {:ok, url} -> redirect(conn, external: url)
      :error -> raise KeilaWeb.NotFoundError
    end
  end

  # Eventletter: the user agent only keeps two known scanners out of the count
  # and is not stored
  @spec count_click(Conn.t(), map()) :: Conn.t()
  def count_click(conn, %{"link_id" => link_id, "hmac" => hmac}) do
    user_agent = conn |> get_req_header("user-agent") |> List.first()

    # Eventletter: nothing is counted in maintenance (ADR 0036)
    count? = not Tracking.bot?(user_agent) and not Keila.Operations.Maintenance.enabled?()

    case Tracking.Counting.count(link_id, hmac, count?: count?) do
      {:ok, url} -> redirect(conn, external: url)
      :error -> raise KeilaWeb.NotFoundError
    end
  end

  @spec track_click(Conn.t(), map()) :: Conn.t()
  def track_click(
        conn,
        %{
          "encoded_url" => encoded_url,
          "message_id" => message_id,
          "hmac" => hmac,
          "link_id" => link_id
        }
      ) do
    case Tracking.track_click_and_get_link(encoded_url, message_id, link_id, hmac) do
      {:ok, url} -> redirect(conn, external: url)
      :error -> raise KeilaWeb.NotFoundError
    end
  end
end
