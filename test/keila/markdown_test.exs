defmodule Keila.MarkdownTest do
  use ExUnit.Case, async: true

  alias Keila.Markdown

  test "escapes the values of attributes" do
    html = Markdown.to_html!(~S{[x](https://example.org "a\" onmouseover=\"b")})

    refute html =~ ~s(onmouseover="b")
    assert html =~ "&quot;"
  end

  test "keeps raw HTML" do
    assert Markdown.to_html!(~s(<div style="color:red">Hello</div>)) =~
             ~s(<div style="color:red">Hello</div>)
  end

  test "links plain addresses" do
    assert Markdown.to_html!("https://example.org/a_b_c") =~
             ~s(<a href="https://example.org/a_b_c">)
  end

  test "sets quotes and dashes typographically" do
    assert Markdown.to_html!(~s("Hello" -- world...)) =~ "“Hello” – world…"
  end

  test "aligns the head cells of a table to the left" do
    html = Markdown.to_html!("| a |\n|---|\n| 1 |")

    assert html =~ ~s(<th style="text-align: left;">a</th>)
  end

  test "keeps headings usable as buttons" do
    assert Markdown.to_html!("#### [Go](https://example.org)") =~
             ~s(<h4><a href="https://example.org">Go</a></h4>)
  end

  test "opens links to other sites in a new tab" do
    html = Markdown.to_html!("[a](https://example.org) [b](/local)")

    assert KeilaWeb.Gettext.MarkdownHelpers.add_target(html) =~
             ~s(<a target="_blank" href="https://example.org">a</a> <a href="/local">b</a>)
  end

  @club_text """
  Dear members,

  the **general assembly** is on Friday.

  - [Sign up](https://example.org/signup)
  - Bring your card

  | Item | Time |
  |------|------|
  | Report | 19:00 |
  """

  test "renders a typical club letter" do
    expected = """
    <p>Dear members,</p>
    <p>the <strong>general assembly</strong> is on Friday.</p>
    <ul>
    <li><a href="https://example.org/signup">Sign up</a></li>
    <li>Bring your card</li>
    </ul>
    <table>
    <thead>
    <tr>
    <th style="text-align: left;">Item</th>
    <th style="text-align: left;">Time</th>
    </tr>
    </thead>
    <tbody>
    <tr>
    <td>Report</td>
    <td>19:00</td>
    </tr>
    </tbody>
    </table>
    """

    assert Markdown.to_html!(@club_text) == String.trim_trailing(expected)
  end

  test "copes with very large and deeply nested texts" do
    inputs = [
      String.duplicate("> ", 100_000) <> "x",
      Enum.map_join(0..3_000, "\n", &(String.duplicate("  ", &1) <> "- x")),
      String.duplicate("[", 100_000) <> "x" <> String.duplicate("](a)", 100_000),
      String.duplicate("*a **b ", 50_000),
      String.duplicate("<div>", 100_000),
      String.duplicate("A paragraph with **bold** text and https://example.org\n\n", 40_000)
    ]

    for input <- inputs do
      assert {:ok, html} = Markdown.to_html(input)
      assert html != ""
    end
  end
end
