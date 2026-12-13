defmodule Keila.EmailTemplatesTest do
  use ExUnit.Case, async: true

  alias Keila.Contacts.Contact
  alias Keila.Mailings.Renderer
  alias Keila.Mailings.Renderer.Input

  @starting_texts [
    "default-markdown-content.md",
    "default-mjml-content.mjml",
    "default-mjml-template.mjml"
  ]

  defp read(name), do: File.read!(Path.join("priv/email_templates", name))

  test "starting texts load nothing from another host" do
    for name <- @starting_texts do
      text = read(name)

      refute text =~ "keila.io", name
      refute text =~ ~r{(src|background-url)="https?://}, name
    end
  end

  test "their pictures come from this instance" do
    output =
      Renderer.render(%Input{
        type: :mjml,
        subject: "s",
        mjml_body: read("default-mjml-content.mjml"),
        contact: %Contact{id: "c_1", first_name: "Jane", email: "jane@example.org", data: %{}},
        assigns: %{"unsubscribe_link" => "https://example.org/u/1"}
      })

    assert output.valid?
    base = KeilaWeb.Router.Helpers.static_url(KeilaWeb.Endpoint, "/")

    for picture <- ["sample-logo.png", "sample-picture.png"] do
      assert output.html_body =~ base <> "images/" <> picture
      assert File.exists?(Path.join("assets/static/images", picture))
    end
  end
end
