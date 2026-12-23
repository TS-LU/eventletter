defmodule KeilaWeb.RecoveryPdf do
  @moduledoc """
  The recovery codes of the second factor on one A4 page, as a `data:` link for
  the page that shows them.

  The file is part of that page: the codes are not sent a second time, nothing of
  them is kept for the download, and the page needs no script for it.

  The text is in the language of the interface. It is set in the standard fonts
  of PDF, which know the characters of Windows-1252. That covers the languages
  the two-factor pages are translated into; any other character is written as
  `?`.
  """

  use KeilaWeb.Gettext

  @left 56
  # Characters per line of the note, so that it stays inside the margins
  @line_length 78

  # Windows-1252 differs from Unicode between 0x80 and 0x9F
  @windows_1252 %{
    ?€ => 0x80,
    ?‚ => 0x82,
    ?„ => 0x84,
    ?… => 0x85,
    ?‘ => 0x91,
    ?’ => 0x92,
    ?“ => 0x93,
    ?” => 0x94,
    ?– => 0x96,
    ?— => 0x97,
    ?Œ => 0x8C,
    ?œ => 0x9C
  }

  @doc "`data:` link with the PDF. `address` is the address of the instance."
  @spec href([String.t()], String.t(), Date.t()) :: String.t()
  def href(codes, address, date \\ Date.utc_today()) do
    "data:application/pdf;base64," <> Base.encode64(document(codes, address, date))
  end

  @doc false
  # The texts of the page in the current language. Public for the test that
  # every translation can be written with the fonts.
  def texts(date) do
    %{
      title: dgettext("two_factor", "Recovery codes"),
      created: dgettext("two_factor", "Created on %{date}", date: Date.to_iso8601(date)),
      note:
        dgettext(
          "two_factor",
          "Each code works once. Anyone who has your password and one of these codes can sign in, so keep this file in a safe place."
        )
    }
  end

  @doc false
  def document(codes, address, date) do
    texts = texts(date)
    note = wrap(texts.note)
    first_code = 708 - length(note) * 16 - 24

    content =
      IO.iodata_to_binary([
        line("F1", 18, 770, texts.title),
        line("F2", 11, 748, address),
        line("F2", 11, 732, texts.created),
        for({part, i} <- Enum.with_index(note), do: line("F2", 11, 708 - i * 16, part)),
        for({code, i} <- Enum.with_index(codes), do: line("F3", 16, first_code - i * 28, code))
      ])

    assemble([
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] " <>
        "/Resources << /Font << /F1 4 0 R /F2 5 0 R /F3 6 0 R >> >> /Contents 7 0 R >>",
      font("Helvetica-Bold"),
      font("Helvetica"),
      font("Courier"),
      "<< /Length #{byte_size(content)} >>\nstream\n#{content}endstream"
    ])
  end

  defp font(name),
    do: "<< /Type /Font /Subtype /Type1 /BaseFont /#{name} /Encoding /WinAnsiEncoding >>"

  defp wrap(text) do
    text
    |> String.split()
    |> Enum.reduce([], fn
      word, [] ->
        [word]

      word, [current | done] ->
        longer = current <> " " <> word

        if String.length(longer) <= @line_length,
          do: [longer | done],
          else: [word, current | done]
    end)
    |> Enum.reverse()
  end

  defp line(font, size, y, text) do
    escaped = text |> String.replace(~r/[\\()]/, "\\\\\\0") |> encode()
    ["BT /#{font} #{size} Tf #{@left} #{y} Td (", escaped, ") Tj ET\n"]
  end

  # Never fails: the page with the codes is shown only once
  defp encode(text) do
    for <<char::utf8 <- text>>, into: <<>> do
      cond do
        char in 0x20..0x7E or char in 0xA0..0xFF -> <<char>>
        byte = @windows_1252[char] -> <<byte>>
        true -> "?"
      end
    end
  end

  # The cross-reference table holds the byte position of every object.
  defp assemble(objects) do
    {body, offsets} =
      objects
      |> Enum.with_index(1)
      |> Enum.reduce({"%PDF-1.4\n", []}, fn {object, number}, {body, offsets} ->
        {body <> "#{number} 0 obj\n" <> object <> "\nendobj\n", [byte_size(body) | offsets]}
      end)

    size = length(objects) + 1

    entries =
      offsets
      |> Enum.reverse()
      |> Enum.map(&[String.pad_leading(Integer.to_string(&1), 10, "0"), " 00000 n \n"])

    IO.iodata_to_binary([
      body,
      "xref\n0 #{size}\n0000000000 65535 f \n",
      entries,
      "trailer\n<< /Size #{size} /Root 1 0 R >>\nstartxref\n#{byte_size(body)}\n%%EOF\n"
    ])
  end
end
