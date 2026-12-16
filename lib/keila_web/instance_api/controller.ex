defmodule KeilaWeb.InstanceApi.Controller do
  @moduledoc "`/api/admin/v1` (ADR 0036)."
  use KeilaWeb, :controller

  alias Keila.InstanceKeys
  alias Keila.Operations.{Maintenance, Metrics, Sending, Status}
  alias KeilaWeb.InstanceApi.{Prometheus, Spec}

  plug KeilaWeb.InstanceApi.Plug, [right: "status"] when action in [:status, :preflight]
  plug KeilaWeb.InstanceApi.Plug, [right: "metrics"] when action == :metrics
  plug KeilaWeb.InstanceApi.Plug, [right: "sending"] when action == :sending
  plug KeilaWeb.InstanceApi.Plug, [right: "maintenance"] when action == :maintenance

  def status(conn, _), do: respond(conn, Status.get(), &json(&1, %{data: &2}))

  def metrics(conn, params) do
    result = Metrics.get(by_project: params["by"] == "project")

    if prometheus?(conn, params) do
      respond(conn, result, fn conn, metrics ->
        conn
        |> put_resp_header("content-type", "text/plain; version=0.0.4; charset=utf-8")
        |> send_resp(200, Prometheus.render(metrics))
      end)
    else
      respond(conn, result, &json(&1, %{data: &2}))
    end
  end

  @doc "Holds or releases sending. The same state twice changes nothing."
  def sending(conn, _) do
    case sending_request(conn.body_params) do
      {:ok, request} ->
        json(conn, %{data: Sending.view(change_sending(request, conn.assigns.instance_key))})

      :error ->
        conn |> put_status(400) |> json(%{errors: [%{code: "invalid_request"}]})
    end
  end

  @doc "Switches the maintenance mode. The same state twice changes nothing."
  def maintenance(conn, _) do
    case maintenance_request(conn.body_params) do
      {:ok, request} ->
        state = change_maintenance(request, conn.assigns.instance_key)
        json(conn, %{data: Maintenance.view(state)})

      :error ->
        conn |> put_status(400) |> json(%{errors: [%{code: "invalid_request"}]})
    end
  end

  # The guard answers every preflight with 403.
  def preflight(conn, _), do: send_resp(conn, 403, "")

  def openapi(conn, _) do
    if InstanceKeys.enabled?(),
      do: json(conn, Spec.spec()),
      else: conn |> put_status(404) |> json(%{errors: [%{code: "not_found"}]})
  end

  @on_resume Map.new(Sending.on_resume_choices(), &{Atom.to_string(&1), &1})

  defp sending_request(%{"state" => "held"} = params) do
    reason = params["reason"]

    if is_nil(reason) or (is_binary(reason) and String.length(reason) <= 200),
      do: {:ok, {:hold, reason}},
      else: :error
  end

  defp sending_request(%{"state" => "open"} = params) do
    case Map.fetch(@on_resume, Map.get(params, "on_resume", "keep_paused")) do
      {:ok, choice} -> {:ok, {:release, choice}}
      :error -> :error
    end
  end

  defp sending_request(_), do: :error

  defp change_sending({:hold, reason}, token) do
    {result, state} = Sending.hold(reason, token.data["hint"])
    if result == :ok, do: InstanceKeys.log(token, "sending_held", state.reason)
    state
  end

  defp change_sending({:release, choice}, token) do
    {result, state} = Sending.release(choice)
    if result == :ok, do: InstanceKeys.log(token, "sending_released", Atom.to_string(choice))
    state
  end

  defp maintenance_request(%{"enabled" => true} = params) do
    message = params["message"]
    seconds = Map.get(params, "retry_after_seconds", 600)

    if (is_nil(message) or (is_binary(message) and String.length(message) <= 200)) and
         is_integer(seconds) and seconds in 1..86_400,
       do: {:ok, {:enable, message, seconds}},
       else: :error
  end

  defp maintenance_request(%{"enabled" => false}), do: {:ok, :disable}
  defp maintenance_request(_), do: :error

  defp change_maintenance({:enable, message, seconds}, token) do
    {result, state} = Maintenance.enable(message, seconds, token.data["hint"])
    if result == :ok, do: InstanceKeys.log(token, "maintenance_on", state.message)
    state
  end

  defp change_maintenance(:disable, token) do
    {result, state} = Maintenance.disable()
    if result == :ok, do: InstanceKeys.log(token, "maintenance_off")
    state
  end

  defp respond(conn, {:ok, data}, render), do: render.(conn, data)

  defp respond(conn, :error, _render) do
    conn
    |> put_resp_header("retry-after", "30")
    |> put_status(503)
    |> json(%{errors: [%{code: "not_available"}]})
  end

  defp prometheus?(_conn, %{"format" => format}), do: format == "prometheus"

  defp prometheus?(conn, _),
    do: conn |> get_req_header("accept") |> Enum.any?(&String.starts_with?(&1, "text/plain"))
end
