defmodule KeilaWeb.InstanceApi.HealthController do
  @moduledoc """
  `/health/live` and `/health/ready` without sign-in (ADR 0036). They say yes or
  no and nothing else: no version, no numbers, no error texts.
  """
  use KeilaWeb, :controller
  alias Keila.Operations.Health

  def live(conn, _) do
    case Health.endpoints() do
      :off -> answer(conn, 404, "not_found")
      _ -> answer(conn, 200, "ok")
    end
  end

  def ready(conn, _) do
    cond do
      Health.endpoints() != :all -> answer(conn, 404, "not_found")
      Health.ready?() -> answer(conn, 200, "ready")
      true -> answer(conn, 503, "not_ready")
    end
  end

  defp answer(conn, code, status) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_status(code)
    |> json(%{status: status})
  end
end
