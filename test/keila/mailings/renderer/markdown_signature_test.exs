defmodule Keila.Mailings.Renderer.MarkdownSignatureTest do
  use ExUnit.Case, async: true

  alias Keila.Contacts.Contact
  alias Keila.Mailings.Renderer
  alias Keila.Mailings.Renderer.Input

  @signature """
  **The board** of {{ contact.first_name }}'s club

  - [Unsubscribe]({{ unsubscribe_link }})
  """

  defp render(input) do
    Renderer.render(%{
      input
      | subject: "s",
        contact: %Contact{id: "c_1", first_name: "Jane", email: "jane@example.org", data: %{}},
        assigns: %{
          "signature" => @signature,
          "unsubscribe_link" => "https://example.org/u/1"
        }
    })
  end

  defp assert_signature(output) do
    assert output.valid?
    assert output.html_body =~ "<strong>The board</strong>"
    assert output.html_body =~ "Jane’s club"
    assert output.html_body =~ ~r{<a[^>]+href="https://example\.org/u/1"[^>]*>\s*Unsubscribe}
  end

  test "renders the signature of a Markdown campaign" do
    output = render(%Input{type: :markdown, text_body: "Hello"})

    assert_signature(output)
    assert output.text_body =~ "**The board** of Jane's club"
  end

  test "renders the signature of a block campaign" do
    %Input{type: :block, json_body: %{"blocks" => []}}
    |> render()
    |> assert_signature()
  end
end
