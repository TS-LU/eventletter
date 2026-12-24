defmodule Keila.Mcp do
  @moduledoc """
  Settings of the interface for AI assistants (MCP, ADR 0041).

  It is off unless `MCP_ENABLED` is set, and always off in the demo.
  """

  @spec enabled?() :: boolean()
  def enabled?, do: config(:enabled, false) and not Keila.Demo.enabled?()

  @doc "Whether projects may give names and answers to assistants (ADR 0043)."
  @spec personal_data?() :: boolean()
  def personal_data?, do: config(:personal_data, false)

  @doc "Requests one key may make per minute; `0` means no limit."
  @spec rate_limit_per_minute() :: non_neg_integer()
  def rate_limit_per_minute, do: config(:rate_limit_per_minute, 60)

  @doc "Hosts whose programs may ask for access (ADR 0042); `*` means any."
  @spec client_hosts() :: [String.t()]
  def client_hosts, do: config(:client_hosts, [])

  defp config(key, default),
    do: :keila |> Application.get_env(__MODULE__, []) |> Keyword.get(key, default)
end
