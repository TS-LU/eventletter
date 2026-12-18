defmodule Keila.LayoutsTest do
  use Keila.DataCase, async: true

  alias Keila.Layouts
  alias Keila.Mailings.Renderer
  alias Keila.Templates
  alias Keila.Templates.Template

  @html_body """
  <html><body>
  <h1>Head</h1>
  <keila-content name="intro">
    Old greeting
  </keila-content>
  <keila-content name="outro">Old farewell</keila-content>
  </body></html>
  """

  defp render(type, template, body \\ "Hello **world**") do
    input = %Renderer.Input{
      type: type,
      subject: "Subject",
      text_body: if(type == :markdown, do: body),
      json_body:
        if(type == :block,
          do: %{"blocks" => [%{"type" => "paragraph", "data" => %{"text" => body}}]}
        ),
      template: template,
      assigns: %{"campaign" => %{"subject" => "Subject"}}
    }

    Renderer.render_preview(input)
  end

  defp classic(assigns), do: %Template{type: :hybrid, assigns: assigns}

  describe "header" do
    test "is put above the content of Markdown campaigns" do
      template =
        classic(%{
          "layout_header" => "**Riverside Choir**",
          "layout_logo_url" => "https://example.org/logo.png"
        })

      output = render(:markdown, template)

      assert output.errors == []
      assert output.html_body =~ "<strong>Riverside Choir</strong>"
      assert output.html_body =~ ~s(src="https://example.org/logo.png")
      assert output.text_body =~ ~r/Riverside Choir\*\*\s+Hello/

      [header_pos, content_pos] =
        Enum.map(["Riverside Choir", "world"], fn text ->
          :binary.match(output.html_body, text) |> elem(0)
        end)

      assert header_pos < content_pos
    end

    test "is put above the content of block campaigns" do
      template = classic(%{"layout_header" => "Riverside Choir"})
      output = render(:block, template, "Block text")

      assert output.errors == []
      assert output.html_body =~ "Riverside Choir"
      assert output.html_body =~ "Block text"
    end

    test "can use Liquid" do
      template = classic(%{"layout_header" => "News for {{ contact.first_name }}"})

      input = %Renderer.Input{
        type: :markdown,
        subject: "Subject",
        text_body: "Text",
        template: template,
        recipient_email: "jane@example.org",
        assigns: %{"contact" => %{"first_name" => "Jane"}}
      }

      assert Renderer.render_preview(input).html_body =~ "News for Jane"
    end

    test "is left out without header and logo" do
      plain = render(:markdown, classic(%{}))
      empty = render(:markdown, classic(%{"layout_header" => " ", "layout_logo_url" => ""}))

      assert plain.html_body == empty.html_body
      refute plain.html_body =~ "layout-logo"
    end

    test "shows only links as logo" do
      output = render(:markdown, classic(%{"layout_logo_url" => "javascript:alert(1)"}))

      refute output.html_body =~ "javascript:"
      refute output.html_body =~ "layout-logo"
    end
  end

  describe "new layout from an existing one" do
    setup do
      group = insert!(:group)
      project = insert!(:project, group: group)
      %{project: project, group: group}
    end

    test "from the classic default layout", %{project: project} do
      base = Layouts.base(project.id, "default")
      assert Layouts.classic?(base)

      values =
        base
        |> Layouts.form_values()
        |> Map.merge(%{
          "name" => "Club layout",
          "header" => "Riverside Choir",
          "logo_url" => "https://example.org/logo.png",
          "signature" => "Riverside Choir · [Unsubscribe]({{ unsubscribe_link }})"
        })

      assert {:ok, template} = Layouts.create(project.id, base, values)
      assert template.name == "Club layout"
      assert template.type == :hybrid
      assert template.project_id == project.id

      assert template.assigns == %{
               "layout_header" => "Riverside Choir",
               "layout_logo_url" => "https://example.org/logo.png",
               "signature" => "Riverside Choir · [Unsubscribe]({{ unsubscribe_link }})"
             }

      assert [%{id: id}] = Templates.get_project_templates(project.id)
      assert id == template.id
    end

    test "keeps the colours of the base layout", %{project: project} do
      {:ok, base} =
        Templates.create_template(project.id, %{
          "name" => "Green",
          "type" => "hybrid",
          "styles" => "#content { background-color: #00ff00; }",
          "assigns" => %{"signature" => "Bye"}
        })

      values = base |> Layouts.form_values() |> Map.put("name", "Green copy")
      assert values["signature"] == "Bye"

      assert {:ok, template} = Layouts.create(project.id, base, values)
      assert template.styles == base.styles
      refute Map.has_key?(template.assigns, "layout_header")
    end

    test "changes the default texts of content slots", %{project: project} do
      {:ok, base} =
        Templates.create_template(project.id, %{
          "name" => "HTML",
          "type" => "html",
          "html_body" => @html_body
        })

      refute Layouts.classic?(base)
      assert Enum.map(Layouts.slots(base), & &1.name) == ["intro", "outro"]

      assert Layouts.form_values(base)["slots"] == %{
               "intro" => "Old greeting",
               "outro" => "Old farewell"
             }

      values = %{"name" => "HTML 2", "slots" => %{"intro" => "Dear members,"}}
      assert {:ok, template} = Layouts.create(project.id, base, values)

      slots = Map.new(Layouts.slots(template), &{&1.name, &1.default_content})
      assert slots == %{"intro" => "Dear members,", "outro" => "Old farewell"}
      assert template.html_body =~ "<h1>Head</h1>"
      assert base.html_body == Templates.get_template(base.id).html_body
    end

    test "a self-closing MJML slot keeps the next slot intact" do
      base = %Template{
        type: :mjml,
        mjml_body: """
        <mjml><mj-body>
        <keila-content name="first" />
        <keila-content name="second">B</keila-content>
        </mj-body></mjml>
        """
      }

      updated = Layouts.put_slot_defaults(base, %{"first" => "A"})
      assert Layouts.form_values(updated)["slots"] == %{"first" => "A", "second" => "B"}
    end

    test "needs a name and a link as logo", %{project: project} do
      base = Layouts.base(project.id, "default")
      values = Layouts.form_values(base)

      assert {:error, changeset} = Layouts.create(project.id, base, values)
      assert changeset.errors[:name]

      values = Map.merge(values, %{"name" => "X", "logo_url" => "logo.png"})
      assert {:error, changeset} = Layouts.create(project.id, base, values)
      assert changeset.errors[:logo_url]
      assert Templates.get_project_templates(project.id) == []
    end

    test "does not start from a layout of another project", %{project: project, group: group} do
      other = insert!(:project, group: group)

      {:ok, foreign} =
        Templates.create_template(other.id, %{"name" => "Foreign", "type" => "hybrid"})

      assert Layouts.base(project.id, foreign.id) == nil
      assert Layouts.base(project.id, "not-an-id") == nil
    end
  end
end
