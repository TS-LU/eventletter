defmodule KeilaWeb.EventletterMenuTest do
  use ExUnit.Case, async: true

  alias KeilaWeb.EventletterMenu

  test "soft hyphens split long German words after their first part" do
    assert EventletterMenu.soft_hyphens("Kampagnenvorlagen") == "Kampagnen\u00ADvorlagen"

    assert EventletterMenu.soft_hyphens("Veranstaltungsarten") ==
             "Veranstal\u00ADtungs\u00ADarten"

    assert EventletterMenu.soft_hyphens("Projekteinstellungen") ==
             "Projekt\u00ADein\u00ADstellungen"

    assert EventletterMenu.soft_hyphens("Kontaktgruppen") == "Kontakt\u00ADgruppen"
    assert EventletterMenu.soft_hyphens("Veranstaltungen") == "Veranstal\u00ADtungen"
    assert EventletterMenu.soft_hyphens("Terminumfragen") == "Termin\u00ADumfragen"
  end

  test "other words stay as they are" do
    for label <- ["Kampagnen", "Projekt", "Campaign templates", "Modèles de campagne"] do
      assert EventletterMenu.soft_hyphens(label) == label
    end
  end
end
