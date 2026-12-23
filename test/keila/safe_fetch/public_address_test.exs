defmodule Keila.SafeFetch.PublicAddressTest do
  use ExUnit.Case, async: true
  alias Keila.SafeFetch.PublicAddress

  @special ~w(0.0.0.0 10.1.2.3 100.64.0.1 127.0.0.1 169.254.169.254 172.16.0.1 172.31.255.255
              192.0.0.192 192.0.2.1 192.88.99.1 192.168.1.1 198.18.0.1 198.51.100.1 203.0.113.1
              224.0.0.1 240.0.0.1 255.255.255.255 168.63.129.16
              :: ::1 ::ffff:127.0.0.1 ::ffff:8.8.8.8 64:ff9b::a9fe:a9fe 64:ff9b:1::1 100::1
              2001::1 2001:db8::1 2002:7f00:1:: 3fff::1 4000::1 fc00::1 fd00:ec2::254 fe80::1
              fec0::1 ff02::1)
  @public ~w(8.8.8.8 9.255.255.255 11.0.0.1 100.63.255.255 100.128.0.1 172.15.0.1 172.32.0.1
             192.167.1.1 192.169.0.1 223.255.255.1 2a00:1450:4001::1 2606:4700::1111)

  for ip <- @special do
    test "#{ip} is not public" do
      refute PublicAddress.public?(parse(unquote(ip)))
    end
  end

  for ip <- @public do
    test "#{ip} is public" do
      assert PublicAddress.public?(parse(unquote(ip)))
    end
  end

  defp parse(ip) do
    {:ok, ip} = ip |> String.to_charlist() |> :inet.parse_strict_address()
    ip
  end
end
