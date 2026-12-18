defmodule Keila.InstanceKeys.Cidr do
  @moduledoc "Address ranges such as `192.0.2.0/24` or `2001:db8::/32`."

  @doc "Reads a range or a single address."
  @spec parse(String.t()) :: {:ok, {:inet.ip_address(), non_neg_integer()}} | :error
  def parse(range) do
    {address, prefix} =
      case String.split(String.trim(range), "/", parts: 2) do
        [address, prefix] -> {address, prefix}
        [address] -> {address, nil}
      end

    with {:ok, ip} <- :inet.parse_strict_address(String.to_charlist(address)),
         {:ok, length} <- prefix_length(prefix, bit_size(bits(ip))) do
      {:ok, normalize_range(ip, length)}
    else
      _ -> :error
    end
  end

  @doc "Whether the address lies in one of the ranges."
  @spec member?(String.t(), [String.t()]) :: boolean()
  def member?(address, ranges) do
    case :inet.parse_strict_address(String.to_charlist(address)) do
      {:ok, ip} -> Enum.any?(ranges, &in_range?(bits(unmap(ip)), parse(&1)))
      _ -> false
    end
  end

  defp in_range?(address, {:ok, {network, length}}) do
    network = bits(network)

    bit_size(network) == bit_size(address) and
      match?(<<_::bitstring-size(^length), _::bitstring>>, address) and
      binary_prefix(address, length) == binary_prefix(network, length)
  end

  defp in_range?(_address, :error), do: false

  defp binary_prefix(bits, length) do
    <<prefix::bitstring-size(^length), _::bitstring>> = bits
    prefix
  end

  defp normalize_range({0, 0, 0, 0, 0, 0xFFFF, _, _} = ip, length) when length >= 96,
    do: {unmap(ip), length - 96}

  defp normalize_range(ip, length), do: {ip, length}

  # An IPv4 address that arrives on an IPv6 socket.
  defp unmap({0, 0, 0, 0, 0, 0xFFFF, high, low}),
    do: {div(high, 256), rem(high, 256), div(low, 256), rem(low, 256)}

  defp unmap(ip), do: ip

  defp bits({a, b, c, d}), do: <<a, b, c, d>>

  defp bits(ip) do
    for part <- Tuple.to_list(ip), into: <<>>, do: <<part::16>>
  end

  defp prefix_length(nil, size), do: {:ok, size}

  defp prefix_length(prefix, size) do
    case Integer.parse(prefix) do
      {length, ""} when length >= 0 and length <= size -> {:ok, length}
      _ -> :error
    end
  end
end
