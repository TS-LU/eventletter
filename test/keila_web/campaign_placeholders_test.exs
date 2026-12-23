defmodule KeilaWeb.CampaignPlaceholdersTest do
  use ExUnit.Case, async: true
  import Phoenix.LiveViewTest, only: [rendered_to_string: 1]

  alias KeilaWeb.CampaignPlaceholders

  test "finds placeholders in subject, text and editor content" do
    campaign = %Keila.Mailings.Campaign{
      subject: "General meeting [DATE]",
      text_body: "See [read more](https://example.org) at [LIEU] on [DATE].",
      json_body: %{"blocks" => [%{"data" => %{"text" => "Agenda [AGENDA 2027]"}}]}
    }

    assert CampaignPlaceholders.find(campaign) == ["[DATE]", "[LIEU]", "[AGENDA 2027]"]
  end

  test "nothing to report for a finished text" do
    assert CampaignPlaceholders.find(%Keila.Mailings.Campaign{
             subject: "Meeting",
             text_body: "Hi"
           }) ==
             []
  end

  test "names unknown placeholders after a line break or tab in every editor" do
    for text <- ["Hello\n%Vornamme%", "Hello\t%Vornamme%", "\r\n%Vornamme%"],
        fields <- [
          %{text_body: text},
          %{json_body: %{"blocks" => [%{"data" => %{"text" => text, "level" => 1}}]}},
          %{text_content: %{"main" => text}},
          %{html_content: %{"main" => text}},
          %{mjml_content: %{"main" => text}}
        ] do
      campaign = struct!(Keila.Mailings.Campaign, fields)
      assert CampaignPlaceholders.find_unknown(campaign) == ["%Vornamme%"], inspect(fields)
    end
  end

  test "names unknown placeholders and those in the preview text" do
    campaign = %Keila.Mailings.Campaign{
      subject: "Hello %Vornamme%",
      preview_text: "News for %Vorname%",
      json_body: %{"blocks" => [%{"data" => %{"text" => "%Prénom% %Nachname%"}}]}
    }

    assert CampaignPlaceholders.find(campaign) == []
    assert CampaignPlaceholders.find_unknown(campaign) == ["%Vornamme%", "%Nachname%"]

    html =
      rendered_to_string(
        CampaignPlaceholders.warning(%{
          __changed__: nil,
          changeset: Ecto.Changeset.change(campaign)
        })
      )

    assert html =~ "Unknown placeholders: %Vornamme%, %Nachname%."
    assert html =~ "Placeholders do not work in the preview text: %Vorname%."
    refute html =~ "Still contains placeholders"
  end
end
