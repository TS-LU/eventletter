defmodule KeilaWeb.AllowedOrigins do
  @moduledoc """
  Eventletter: further addresses under which the live parts of the interface
  may be used, set with `URL_ADDITIONAL_ORIGINS`.

  Without the variable only the host of `URL_HOST` is accepted. With it, the
  host of `URL_HOST` and the listed origins are accepted. Each entry is one
  complete origin such as `http://192.168.1.20:4000`. Wildcards are refused.
  """

  @doc """
  Returns the value for the `:check_origin` option of the endpoint, or `nil`
  if the default has to stay. Raises `ArgumentError` for an invalid entry.
  """
  @spec check_origin(String.t() | nil, String.t() | nil) :: [String.t()] | nil
  def check_origin(url_host, additional) do
    case parse(additional) do
      [] -> nil
      origins -> ["//" <> primary_host(url_host) | origins]
    end
  end

  @doc "Splits the comma-separated list of origins and checks every entry."
  @spec parse(String.t() | nil) :: [String.t()]
  def parse(nil), do: []

  def parse(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(&parse_origin!/1)
    |> Enum.uniq()
  end

  defp primary_host(host) when host in [nil, ""], do: "localhost"
  defp primary_host(host), do: host

  # Browsers send scheme and host in lower case and no path.
  defp parse_origin!(entry) do
    origin = entry |> String.downcase() |> String.trim_trailing("/")

    with false <- String.contains?(origin, "*"),
         {:ok, %URI{scheme: scheme, host: host, userinfo: nil} = uri}
         when scheme in ["http", "https"] and is_binary(host) and host != "" <- URI.new(origin),
         %URI{path: nil, query: nil, fragment: nil} <- uri do
      origin
    else
      _ ->
        raise ArgumentError,
              "invalid entry #{inspect(entry)} in URL_ADDITIONAL_ORIGINS. " <>
                "Use complete addresses separated by commas, without path or wildcard, " <>
                "for example http://192.168.1.20:4000,https://box.example.ts.net"
    end
  end
end
