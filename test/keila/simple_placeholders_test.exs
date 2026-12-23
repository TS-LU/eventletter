defmodule Keila.SimplePlaceholdersTest do
  use ExUnit.Case, async: true

  alias Keila.Contacts.Contact
  alias Keila.Mailings.Campaign
  alias Keila.Mailings.CampaignRenderer
  alias Keila.SimplePlaceholders

  @jane %Contact{id: "c_1", first_name: "Jane", last_name: "Doe", email: "jane@example.org"}
  @nameless %Contact{id: "c_2", email: "info@example.org"}

  defp render(fields, contact) do
    {type, fields} = Keyword.pop(fields, :type, :text)

    output =
      %Campaign{id: "mc_1", project_id: "p_1", settings: %Campaign.Settings{type: type}}
      |> struct!(fields)
      |> CampaignRenderer.render_preview(contact)

    assert output.valid?, inspect(output.errors)
    output
  end

  defp text(text, contact), do: render([text_body: text <> "|end"], contact).text_body |> cut()
  defp subject(text, contact), do: render([subject: text], contact).subject

  defp markdown(text, contact) do
    render([type: :markdown, text_body: text], contact).html_body
    |> Floki.parse_document!()
    |> Floki.find("body")
    |> Floki.raw_html()
  end

  defp cut(text), do: text |> String.split("|end") |> hd()

  defp html_text(fields, contact) do
    render(fields, contact).html_body
    |> Floki.parse_document!()
    |> Floki.filter_out("head")
    |> Floki.text()
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  describe "spellings" do
    test "work in every language and in upper and lower case" do
      for placeholder <- [
            "%Vorname%",
            "%Prénom%",
            "%Prenom%",
            "%First name%",
            "%vorname%",
            "%Virnumm%"
          ] do
        assert subject("Hi #{placeholder}!", @jane) == "Hi Jane!"
      end

      for placeholder <- ["%Name%", "%Nom complet%", "%Nom%", "%Numm%", "%NAME%"] do
        assert subject("Hi #{placeholder}!", @jane) == "Hi Jane Doe!"
      end

      for placeholder <- ["%E-Mail%", "%E-mail%", "%Email%"] do
        assert subject("To #{placeholder}", @jane) == "To jane@example.org"
      end
    end

    test "every placeholder of the buttons is known" do
      for key <- SimplePlaceholders.keys(), locale <- ["de", "fr", "en", "lb"] do
        text = SimplePlaceholders.text(key, locale)
        assert SimplePlaceholders.unknown(text) == []
        refute subject(text, @jane) =~ "%"
      end
    end
  end

  describe "a contact without a name" do
    test "the placeholder and the space before it are left out" do
      assert text("Hello %First name%,\n\nnews", @nameless) == "Hello,\n\nnews"
      assert subject("Hello %Name%!", @nameless) == "Hello!"
      assert subject("Hello %Name%!", %{@nameless | first_name: "", last_name: ""}) == "Hello!"
    end

    test "at the start of a line the comma goes as well" do
      assert subject("%Vorname%, are you coming?", @nameless) == "are you coming?"
      assert text("News\n%Vorname%, are you coming?", @nameless) == "News\nare you coming?"
      assert subject("%Vorname%, are you coming?", @jane) == "Jane, are you coming?"
      assert text("One\n%Vorname%\nTwo", @nameless) == "One\n\nTwo"
    end

    test "two placeholders in a row" do
      assert text("Hello %Vorname% %E-Mail%.", @nameless) == "Hello info@example.org."
      assert text("Hello %Vorname% %Name%.", @nameless) == "Hello."
    end

    test "only the last name is known" do
      contact = %{@nameless | last_name: "Doe"}
      assert subject("Hello %Vorname%!", contact) == "Hello!"
      assert subject("Hello %Name%!", contact) == "Hello Doe!"
    end

    test "emphasis around the placeholder leaves nothing behind" do
      markdown = [type: :markdown, text_body: "Hello **%Vorname%**, news"]
      assert html_text(markdown, @nameless) =~ "Hello, news"
      assert render(markdown, @jane).html_body =~ ~r{<strong[^>]*>Jane</strong>, news}

      html = [type: :html, html_body: "<p>Hello <strong>%Vorname%</strong>, news</p>"]
      assert html_text(html, @nameless) == "Hello, news"
      assert html_text(html, @jane) == "Hello Jane, news"
    end

    test "Markdown stays intact" do
      for {source, nameless, jane} <- [
            {"# %Vorname%, welcome", "# welcome", "# Jane, welcome"},
            {"- %Vorname%, hi", "- hi", "- Jane, hi"},
            {"* %Vorname%, hi", "* hi", "* Jane, hi"},
            {"+ %Vorname%, hi", "+ hi", "+ Jane, hi"},
            {"1. %Vorname%, hi", "1. hi", "1. Jane, hi"},
            {"> %Vorname%, hi", "> hi", "> Jane, hi"},
            {"> - **%Vorname%**, hi", "> - hi", "> - **Jane**, hi"},
            {"News\n\n  - %Vorname%, hi", "News\n\n  - hi", "News\n\n  - Jane, hi"},
            {"**%Vorname% and family**", "**and family**", "**Jane and family**"},
            {"Hello **%Vorname% and family**", "Hello **and family**",
             "Hello **Jane and family**"},
            {"**%Vorname%, are you coming?**", "**are you coming?**",
             "**Jane, are you coming?**"},
            {"Hello *%Vorname% %Name%*!", "Hello!", "Hello *Jane Jane Doe*!"},
            {"**%Vorname%** _%Name%_, hi", "hi", "**Jane** _Jane Doe_, hi"},
            {"**Hello %Vorname%**, hi", "**Hello**, hi", "**Hello Jane**, hi"},
            {"**Hello**%Vorname%, hi", "**Hello**, hi", "**Hello**Jane, hi"},
            {"%Vorname% and family", "and family", "Jane and family"}
          ] do
        assert markdown(source, @nameless) == markdown(nameless, @nameless), source
        assert markdown(source, @jane) == markdown(jane, @jane), source
      end

      last_name = %{@nameless | last_name: "Doe"}

      assert markdown("Hello *%Vorname% %Name%*!", last_name) ==
               markdown("Hello *Doe*!", last_name)
    end

    test "an emphasis that goes on in HTML" do
      for {body, expected} <- [
            {"<p><b>%Vorname%, are you coming?</b></p>", "are you coming?"},
            {"<p>Hello <b>%Vorname% and family</b></p>", "Hello and family"},
            {"<p>Hello <b><i>%Vorname% %Name%</i></b>!</p>", "Hello!"}
          ],
          do: assert(html_text([type: :html, html_body: body], @nameless) == expected)
    end

    test "at the start of a paragraph in HTML" do
      for body <- ["<p>%Vorname%, news</p>", "<p><b>%Vorname%</b>,&nbsp;news</p>"] do
        assert html_text([type: :html, html_body: body], @nameless) == "news"
        assert html_text([type: :html, html_body: body], @jane) == "Jane, news"
      end
    end
  end

  describe "editors" do
    test "Markdown, block, MJML and HTML" do
      block = %{"blocks" => [%{"type" => "paragraph", "data" => %{"text" => "Hello %Name%!"}}]}

      mjml =
        "<mjml><mj-body><mj-section><mj-column><mj-text>Hello %Name%!</mj-text></mj-column></mj-section></mj-body></mjml>"

      for fields <- [
            [type: :markdown, text_body: "Hello %Name%!"],
            [type: :block, json_body: block],
            [type: :mjml, mjml_body: mjml],
            [type: :html, html_body: "<p>Hello&nbsp;%Name%!</p>"]
          ] do
        assert html_text(fields, @jane) =~ "Hello Jane Doe!"
        assert html_text(fields, @nameless) =~ "Hello!"
      end
    end

    test "content slots of a layout" do
      template = %Keila.Templates.Template{
        type: :html,
        html_body: ~s(<body><keila-content name="main"></keila-content></body>)
      }

      fields = [
        type: :html,
        html_content: %{"main" => "<p>Hello <b>%Name%</b>!</p>"},
        template: template
      ]

      assert html_text(fields, @jane) =~ "Hello Jane Doe!"
      assert html_text(fields, @nameless) =~ "Hello!"
    end

    test "the preview uses the sample contact" do
      campaign = %Campaign{
        subject: "Hello %Vorname%",
        text_body: "%E-Mail%",
        settings: %Campaign.Settings{type: :text}
      }

      output = CampaignRenderer.render_preview(campaign)
      assert output.subject == "Hello Jane"
      assert output.text_body =~ "jane.doe@example.com"
    end

    test "without a contact, as in the public archive" do
      campaign = %Campaign{
        text_body: "Hello %Vorname%! %E-Mail%",
        settings: %Campaign.Settings{type: :text}
      }

      assert %{valid?: true, text_body: "Hello!" <> _} =
               CampaignRenderer.render_preview(campaign, nil)
    end
  end

  describe "the subject in a layout" do
    @mjml "<mjml><mj-head><mj-title>{{ campaign.subject }}</mj-title></mj-head>" <>
            "<mj-body><mj-section><mj-column><mj-text>Hi</mj-text></mj-column></mj-section></mj-body></mjml>"

    @bodies [
      [type: :markdown, text_body: "Hi"],
      [type: :block, json_body: %{"blocks" => []}],
      [type: :mjml, mjml_body: @mjml],
      [
        type: :html,
        html_body:
          "<html><head><title>{{ campaign.subject }}</title></head><body>Hi</body></html>"
      ]
    ]

    defp title(fields, contact) do
      render(fields, contact).html_body
      |> Floki.parse_document!()
      |> Floki.find("title")
      |> Floki.text()
      |> String.trim()
    end

    test "has the name of the contact, or none" do
      for body <- @bodies, subject <- ["%Vorname%, are you in?", "Hi {{ contact.first_name }}"] do
        fields = [subject: subject] ++ body
        assert title(fields, @jane) == render(fields, @jane).subject
      end

      for body <- @bodies do
        fields = [subject: "%Vorname%, are you coming?"] ++ body
        assert title(fields, @jane) == "Jane, are you coming?"
        assert title(fields, @nameless) == "are you coming?"
        assert title(fields, nil) == "are you coming?"
      end
    end

    test "gets no markup from the contact" do
      contact = %{@jane | first_name: ~s(</title></mj-title><img src="x"> A&B)}

      for body <- @bodies, subject <- ["Hi %Vorname%", "Hi {{ contact.first_name }}"] do
        html = render([subject: subject] ++ body, contact).html_body
        assert html =~ "A&"
        assert html |> Floki.parse_document!() |> Floki.find("img[src=x]") == []
      end
    end

    test "stays in an attribute with single quotes" do
      image = "<img src='https://example.org/a.png' alt='{{ campaign.subject }}'>"

      mjml =
        "<mjml><mj-body><mj-section><mj-column>" <>
          "<mj-image src='https://example.org/a.png' alt='{{ campaign.subject }}' />" <>
          "</mj-column></mj-section></mj-body></mjml>"

      for body <- [
            [type: :html, html_body: "<html><body>#{image}</body></html>"],
            [type: :mjml, mjml_body: mjml]
          ],
          subject <- ["Hi %Vorname%", "Hi {{ contact.first_name }}"],
          {name, shown} <- [{"O'Neil", "O’Neil"}, {"x' onerror='y", "x’ onerror=’y"}] do
        html = render([subject: subject] ++ body, %{@jane | first_name: name}).html_body
        document = Floki.parse_document!(html)
        assert Floki.attribute(document, "img", "alt") == ["Hi " <> shown]
        assert Floki.attribute(document, "img", "onerror") == []
      end
    end
  end

  test "a name is text and never code" do
    contact = %{@jane | first_name: "<b>A&B</b> {{ contact.email }}"}

    block = %{"blocks" => [%{"type" => "paragraph", "data" => %{"text" => "Hi %Vorname%"}}]}

    for fields <- [
          [type: :html, html_body: "<p>Hi %Vorname%</p>"],
          [type: :block, json_body: block]
        ] do
      assert html_text(fields, contact) =~ "Hi <b>A&B</b> {{ contact.email }}"
    end

    markdown = render([type: :markdown, text_body: "Hi %Vorname%"], contact).html_body
    assert markdown =~ "A&amp;B"
    refute markdown =~ "<b>"

    assert subject("Hi %Vorname%", contact) == "Hi <b>A&B</b> {{ contact.email }}"
  end

  test "long texts take no more than linear time" do
    for text <- [
          String.duplicate("\n", 100_000) <> "%Vorname%",
          String.duplicate("{{ % ", 50_000),
          String.duplicate("{% raw %} % ", 50_000),
          String.duplicate("<b>", 50_000) <> "%Vorname%",
          String.duplicate("- ", 50_000) <> "%Vorname%"
        ],
        type <- [:markdown, :html] do
      campaign = %Campaign{
        text_body: text,
        html_body: text,
        settings: %Campaign.Settings{type: type}
      }

      {time, _input} = :timer.tc(fn -> CampaignRenderer.to_input(campaign, @nameless) end)
      assert time < 2_000_000, "#{type}: #{String.slice(text, 0, 10)} took #{time} µs"
    end
  end

  describe "existing campaigns" do
    test "are passed on unchanged" do
      for text <- [
            "Hello {{ contact.first_name | default: \"there\" }}!",
            "50% of 100%, 20 % and 5 %",
            "https://example.org/%C3%BCber%20uns",
            "<td style=\"width:50%;height:100%\">",
            "{% if contact.first_name %}{{ \"%Name%\" }}{% endif %}",
            "{% raw %}%Name%{% endraw %}",
            "[DATE] %Unknown%"
          ] do
        campaign = %Campaign{
          subject: text,
          text_body: text,
          html_body: text,
          mjml_body: text,
          json_body: %{"blocks" => [%{"data" => %{"text" => text, "level" => 1}}]},
          settings: %Campaign.Settings{type: :html}
        }

        input = CampaignRenderer.to_input(campaign, @jane)

        for field <- [:subject, :text_body, :html_body, :mjml_body, :json_body],
            do: assert(Map.fetch!(input, field) == Map.fetch!(campaign, field))

        refute Map.has_key?(input.assigns, "placeholders")
      end
    end

    test "Liquid and placeholders can be mixed" do
      assert subject("{{ contact.first_name }} / %Vorname%", @jane) == "Jane / Jane"
    end
  end

  describe "unknown/1" do
    test "names misspelled placeholders" do
      assert SimplePlaceholders.unknown("Hi %Vornamme% and %Last name%, %Name%") ==
               ["%Vornamme%", "%Last name%"]
    end

    test "ignores percentages, addresses and Liquid" do
      for text <- [
            "50 % off and 20 %",
            "50% off and 20%",
            "50%ige and 20%ige",
            "https://example.org/%C3%BCber%20uns",
            "%C3%BCber%20uns",
            "mailto:a@example.org?subject=%c3%bcber%20uns",
            "{%if a%}b{%endif%}",
            "width:50%;height:auto"
          ],
          do: assert(SimplePlaceholders.unknown(text) == [], text)
    end
  end
end
