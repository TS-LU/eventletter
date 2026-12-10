defmodule Keila.Themes.Color do
  @moduledoc """
  Colour helpers for themes: parsing `#rrggbb`, mixing, and the WCAG
  contrast ratio.
  """

  @type rgb :: {0..255, 0..255, 0..255}

  @doc "Parses `#rrggbb` (case-insensitive). Returns `:error` for anything else."
  @spec parse(String.t() | nil) :: {:ok, rgb()} | :error
  def parse("#" <> hex) when byte_size(hex) == 6 do
    case Base.decode16(hex, case: :mixed) do
      {:ok, <<r, g, b>>} -> {:ok, {r, g, b}}
      :error -> :error
    end
  end

  def parse(_value), do: :error

  @doc "Returns `true` for a colour in the form `#rrggbb`."
  @spec valid?(term()) :: boolean()
  def valid?(value), do: match?({:ok, _}, parse(value))

  @doc "Formats a colour as `#rrggbb`."
  @spec to_hex(rgb()) :: String.t()
  def to_hex({r, g, b}), do: "#" <> Base.encode16(<<r, g, b>>, case: :lower)

  @doc "Formats a colour as `r g b` for use in CSS `rgb(var(--x) / <alpha>)`."
  @spec to_channels(rgb()) :: String.t()
  def to_channels({r, g, b}), do: "#{r} #{g} #{b}"

  @doc "Mixes `color` with `other`; `amount` 0.0 keeps `color`, 1.0 gives `other`."
  @spec mix(rgb(), rgb(), float()) :: rgb()
  def mix({r1, g1, b1}, {r2, g2, b2}, amount) do
    channel = fn a, b -> round(a + (b - a) * amount) end
    {channel.(r1, r2), channel.(g1, g2), channel.(b1, b2)}
  end

  @doc "WCAG 2 contrast ratio between two colours (1.0 to 21.0)."
  @spec contrast(rgb(), rgb()) :: float()
  def contrast(a, b) do
    [la, lb] = Enum.sort([luminance(a), luminance(b)], :desc)
    (la + 0.05) / (lb + 0.05)
  end

  defp luminance({r, g, b}) do
    [r, g, b] = Enum.map([r, g, b], &linear/1)
    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  defp linear(channel) do
    c = channel / 255
    if c <= 0.03928, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
  end
end
