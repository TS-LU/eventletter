defmodule Keila.TablesTest do
  use ExUnit.Case, async: true

  alias Keila.Tables

  defp files(binary) do
    {:ok, files} = :zip.extract(binary, [:memory])
    Map.new(files, fn {name, content} -> {to_string(name), content} end)
  end

  test "a CSV file of one sheet has no title row" do
    assert Tables.csv([{"One", [["a", "b"], [1, nil]]}]) == "\uFEFFa,b\r\n1,\r\n"
  end

  test "safe_text puts a quote before what a spreadsheet would read as a formula" do
    for value <- ["=1+1", "+1", "-1", "@a", "\tx", "\rx"] do
      assert Tables.safe_text(value) == "'" <> value
    end

    assert Tables.safe_text("Anna =") == "Anna ="
    assert Tables.safe_text(nil) == nil
  end

  test "a CSV file of several sheets names them" do
    csv = Tables.csv([{"One", [["a"]]}, {"Two", [["b"]]}])
    assert csv == "\uFEFFOne\r\na\r\n\r\nTwo\r\nb\r\n"
  end

  test "values that look like formulas stay text" do
    for value <- ["=1+1", "+1", "-1", "@a", "\tx", "\rx"] do
      assert Tables.csv([{"S", [[value]]}]) =~ "'"
    end

    sheet = files(Tables.xlsx([{"S", [["=1+1"]]}]))["xl/worksheets/sheet1.xml"]
    assert sheet =~ ~s(<c t="inlineStr"><is><t xml:space="preserve">=1+1</t></is></c>)
    refute sheet =~ "<f>"
  end

  test "an XLSX workbook has one worksheet per sheet" do
    files =
      files(Tables.xlsx([{"A/B [x]", [["<&>", 2, 1.5, nil, "a\u0001b"]]}, {"a b  x", []}]))

    sheet = files["xl/worksheets/sheet1.xml"]
    assert sheet =~ "&lt;&amp;&gt;"
    assert sheet =~ "<c><v>2</v></c><c><v>1.5</v></c><c/>"
    assert sheet =~ ">ab</t>"
    assert files["xl/worksheets/sheet2.xml"]
    assert files["xl/workbook.xml"] =~ ~s(name="A B  x")
    assert files["xl/workbook.xml"] =~ ~s(name="a b  x 2")

    # Every part is well formed XML.
    for {_name, xml} <- files do
      assert {_, _} = xml |> :binary.bin_to_list() |> :xmerl_scan.string()
    end
  end
end
