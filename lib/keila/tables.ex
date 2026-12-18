defmodule Keila.Tables do
  @moduledoc """
  Writes tables as CSV or XLSX files (ADR 0025). A table is a list of sheets,
  each a name and its rows. Text is always written as text: nothing a person
  typed can become a formula.
  """

  @type cell :: String.t() | number() | atom() | nil
  @type sheet :: {String.t(), [[cell()]]}

  # Without this mark, spreadsheet programs read accented letters wrongly.
  @byte_order_mark "\uFEFF"

  @doc "One CSV file in UTF-8. With several sheets, each starts with its name."
  @spec csv([sheet()]) :: binary()
  def csv([{_name, rows}]), do: @byte_order_mark <> Keila.Events.to_csv(rows)

  def csv(sheets) do
    @byte_order_mark <>
      Enum.map_join(sheets, "\r\n", fn {name, rows} ->
        Keila.Events.to_csv([[name] | rows])
      end)
  end

  @doc """
  Text for a cell of a CSV file that a spreadsheet program never reads as a
  formula: a leading `=`, `+`, `-`, `@`, tab or carriage return gets a `'` in
  front.
  """
  @spec safe_text(String.t() | nil) :: String.t() | nil
  def safe_text(value) when is_binary(value) do
    if String.starts_with?(value, ["=", "+", "-", "@", "\t", "\r", "\n"]),
      do: "'" <> value,
      else: value
  end

  def safe_text(nil), do: nil

  @doc "An XLSX workbook with one worksheet per sheet."
  @spec xlsx([sheet()]) :: binary()
  def xlsx(sheets) do
    names = sheet_names(Enum.map(sheets, &elem(&1, 0)))

    worksheets =
      sheets
      |> Enum.with_index(1)
      |> Enum.map(fn {{_name, rows}, i} -> {"xl/worksheets/sheet#{i}.xml", worksheet(rows)} end)

    files =
      [
        {"[Content_Types].xml", content_types(length(sheets))},
        {"_rels/.rels", root_rels()},
        {"xl/workbook.xml", workbook(names)},
        {"xl/_rels/workbook.xml.rels", workbook_rels(length(sheets))}
      ] ++ worksheets

    entries = Enum.map(files, fn {path, xml} -> {String.to_charlist(path), xml} end)
    {:ok, {_, binary}} = :zip.create(~c"table.xlsx", entries, [:memory])
    binary
  end

  @header ~s(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>)
  @main "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
  @relationships "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  @package "http://schemas.openxmlformats.org/package/2006"

  defp worksheet(rows) do
    body =
      Enum.map(rows, fn row ->
        ["<row>", Enum.map(row, &cell/1), "</row>"]
      end)

    IO.iodata_to_binary([
      @header,
      ~s(<worksheet xmlns="#{@main}"><sheetData>),
      body,
      "</sheetData></worksheet>"
    ])
  end

  # Cells without a reference are placed one after the other.
  defp cell(nil), do: "<c/>"
  defp cell(value) when is_number(value), do: ["<c><v>", to_string(value), "</v></c>"]

  defp cell(value) do
    [~s(<c t="inlineStr"><is><t xml:space="preserve">), escape(to_string(value)), "</t></is></c>"]
  end

  # Characters XML cannot hold are left out.
  defp escape(text) do
    text
    |> String.replace(
      ~r/[^\x{9}\x{A}\x{D}\x{20}-\x{D7FF}\x{E000}-\x{FFFD}\x{10000}-\x{10FFFF}]/u,
      ""
    )
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end

  # Excel allows 31 characters, none of []:*?/\ and every name only once.
  defp sheet_names(names) do
    names
    |> Enum.map(fn name ->
      case name |> String.replace(~r/[\[\]:*?\/\\]/u, " ") |> String.trim() do
        "" -> "Sheet"
        name -> String.slice(name, 0, 28)
      end
    end)
    |> Enum.reduce([], fn name, taken ->
      unique =
        Stream.iterate(1, &(&1 + 1))
        |> Stream.map(fn
          1 -> name
          n -> "#{name} #{n}"
        end)
        |> Enum.find(
          &(String.downcase(&1) not in Enum.map(taken, fn t -> String.downcase(t) end))
        )

      taken ++ [unique]
    end)
  end

  defp content_types(count) do
    sheets =
      for i <- 1..count do
        ~s(<Override PartName="/xl/worksheets/sheet#{i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>)
      end

    IO.iodata_to_binary([
      @header,
      ~s(<Types xmlns="#{@package}/content-types">),
      ~s(<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>),
      ~s(<Default Extension="xml" ContentType="application/xml"/>),
      ~s(<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>),
      sheets,
      "</Types>"
    ])
  end

  defp root_rels do
    @header <>
      ~s(<Relationships xmlns="#{@package}/relationships">) <>
      ~s(<Relationship Id="rId1" Type="#{@relationships}/officeDocument" Target="xl/workbook.xml"/>) <>
      "</Relationships>"
  end

  defp workbook(names) do
    sheets =
      names
      |> Enum.with_index(1)
      |> Enum.map(fn {name, i} ->
        [~s(<sheet name="), escape(name), ~s(" sheetId="#{i}" r:id="rId#{i}"/>)]
      end)

    IO.iodata_to_binary([
      @header,
      ~s(<workbook xmlns="#{@main}" xmlns:r="#{@relationships}"><sheets>),
      sheets,
      "</sheets></workbook>"
    ])
  end

  defp workbook_rels(count) do
    relationships =
      for i <- 1..count do
        ~s(<Relationship Id="rId#{i}" Type="#{@relationships}/worksheet" Target="worksheets/sheet#{i}.xml"/>)
      end

    IO.iodata_to_binary([
      @header,
      ~s(<Relationships xmlns="#{@package}/relationships">),
      relationships,
      "</Relationships>"
    ])
  end
end
