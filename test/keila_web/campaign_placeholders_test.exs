defmodule KeilaWeb.CampaignPlaceholdersTest do
  use ExUnit.Case, async: true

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
end
