defmodule Keila.Mailings.DefaultTextLayoutTest do
  use ExUnit.Case, async: true

  alias Keila.Mailings.Renderer

  @layout File.read!("priv/email_templates/default-text-template.txt")

  defp render(layout) do
    %Renderer.Input{subject: "News", type: :text, text_body: layout}
    |> Renderer.render_preview()
  end

  test "the shipped text layout shows the unsubscribe address" do
    assert @layout =~ "{{ unsubscribe_link }}"
    assert render("Unsubscribe: {{ unsubscribe_link }}").text_body =~ "#unsubscribe-preview-link"
  end

  test "copies with the former placeholder keep working" do
    assert render("Unsubscribe: {{ unsubscribe_url }}").text_body =~ "#unsubscribe-preview-link"
  end
end
