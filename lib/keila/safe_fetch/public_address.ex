defmodule Keila.SafeFetch.PublicAddress do
  @moduledoc """
  Decides whether an IP address belongs to the public internet.

  The ranges come from the IANA registries of special-purpose addresses for
  IPv4 and IPv6. Whatever is not clearly public counts as not public.
  """
  import Bitwise

  @denied_ipv4 [
    {{0, 0, 0, 0}, 8},
    {{10, 0, 0, 0}, 8},
    {{100, 64, 0, 0}, 10},
    {{127, 0, 0, 0}, 8},
    {{169, 254, 0, 0}, 16},
    {{172, 16, 0, 0}, 12},
    {{192, 0, 0, 0}, 24},
    {{192, 0, 2, 0}, 24},
    {{192, 88, 99, 0}, 24},
    {{192, 168, 0, 0}, 16},
    {{198, 18, 0, 0}, 15},
    {{198, 51, 100, 0}, 24},
    {{203, 0, 113, 0}, 24},
    {{224, 0, 0, 0}, 4},
    {{240, 0, 0, 0}, 4},
    # In a public range, but the platform's own service inside Azure
    {{168, 63, 129, 16}, 32}
  ]

  # Only this range is in use on the public internet, minus the special ones in it.
  @global_ipv6 {{0x2000, 0, 0, 0, 0, 0, 0, 0}, 3}
  @denied_ipv6 [
    {{0x2001, 0, 0, 0, 0, 0, 0, 0}, 23},
    {{0x2001, 0xDB8, 0, 0, 0, 0, 0, 0}, 32},
    {{0x2002, 0, 0, 0, 0, 0, 0, 0}, 16},
    {{0x3FFF, 0, 0, 0, 0, 0, 0, 0}, 20}
  ]

  @spec public?(:inet.ip_address()) :: boolean()
  def public?(ip) when tuple_size(ip) == 4 do
    not Enum.any?(@denied_ipv4, &within?(ip, &1))
  end

  def public?(ip) when tuple_size(ip) == 8 do
    within?(ip, @global_ipv6) and not Enum.any?(@denied_ipv6, &within?(ip, &1))
  end

  defp within?(ip, {network, bits}) do
    shift = total_bits(ip) - bits
    to_number(ip) >>> shift == to_number(network) >>> shift
  end

  defp total_bits(ip) when tuple_size(ip) == 4, do: 32
  defp total_bits(ip) when tuple_size(ip) == 8, do: 128

  defp to_number(ip) do
    part_bits = div(total_bits(ip), tuple_size(ip))
    ip |> Tuple.to_list() |> Enum.reduce(0, &((&2 <<< part_bits) + &1))
  end
end
