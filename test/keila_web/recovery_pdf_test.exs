defmodule KeilaWeb.RecoveryPdfTest do
  use ExUnit.Case, async: true
  alias KeilaWeb.RecoveryPdf

  @codes ~w(aaaaa-bbbbb ccccc-ddddd eeeee-fffff)
  @address "https://events.example.org"
  @date ~D[2026-12-22]

  defp pdf(locale \\ "en", codes \\ @codes, address \\ @address) do
    Gettext.with_locale(KeilaWeb.Gettext.Backend, locale, fn ->
      "data:application/pdf;base64," <> data = RecoveryPdf.href(codes, address, @date)
      Base.decode64!(data)
    end)
  end

  test "is one page with the title, the address, the date and every code" do
    pdf = pdf()

    assert String.starts_with?(pdf, "%PDF-1.4\n")
    assert String.ends_with?(pdf, "%%EOF\n")
    assert pdf =~ "/Count 1"
    assert pdf =~ "(Recovery codes) Tj"
    assert pdf =~ "(#{@address}) Tj"
    assert pdf =~ "(Created on 2026-12-22) Tj"
    for code <- @codes, do: assert(pdf =~ "(#{code}) Tj")
  end

  test "the cross-reference table points to every object" do
    pdf = pdf("de")
    [_, table] = Regex.run(~r/startxref\n(\d+)\n/, pdf)
    at = String.to_integer(table)
    assert binary_part(pdf, at, 4) == "xref"

    offsets = Regex.scan(~r/^(\d{10}) 00000 n $/m, pdf, capture: :all_but_first)
    assert length(offsets) == 7

    for {[offset], number} <- Enum.with_index(offsets, 1) do
      start = "#{number} 0 obj\n"
      assert binary_part(pdf, String.to_integer(offset), byte_size(start)) == start
    end
  end

  test "escapes brackets and backslashes" do
    assert pdf("en", ["a(b)c\\d"]) =~ "(a\\(b\\)c\\\\d) Tj"
  end

  test "writes letters with accents as one byte of Windows-1252" do
    # "Créé le" in the French note, "Ersatzcoden" and "dëse" in the Luxembourgish one
    assert pdf("fr") =~ <<"(Cr", 0xE9, 0xE9, " le 2026-12-22) Tj">>
    assert pdf("lb") =~ <<"d", 0xEB, "se">>
    assert pdf("en", ["é’„"]) =~ <<0xE9, 0x92, 0x84>>
    assert pdf("en", ["ő"]) =~ "(?) Tj"
  end

  test "every translation can be written with the fonts" do
    for locale <- Gettext.known_locales(KeilaWeb.Gettext.Backend) do
      refute pdf(locale) =~ ~r/\?[^\n]*\) Tj/, "a character of #{locale} is not in Windows-1252"
    end
  end
end
