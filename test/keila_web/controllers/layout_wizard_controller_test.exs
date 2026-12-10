defmodule KeilaWeb.LayoutWizardControllerTest do
  use KeilaWeb.ConnCase
  import Phoenix.LiveViewTest

  alias Keila.Templates
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    %{conn: conn, project: project}
  end

  test "layouts are called layouts", %{conn: conn, project: project} do
    html = html_response(get(conn, Routes.template_path(conn, :index, project.id)), 200)
    assert html =~ "Layouts"
    assert html =~ "New layout without HTML"
  end

  test "create a classic layout with header and logo", %{conn: conn, project: project} do
    {:ok, lv, html} = live(get(conn, Routes.layout_wizard_path(conn, :new, project.id)))
    assert html =~ "New layout without HTML"
    assert html =~ "Classic layout (default)"

    html =
      lv
      |> element("#layout-wizard")
      |> render_change(%{
        layout: %{base: "default", name: "Club", header: "Riverside Choir News"}
      })

    assert html =~ "Riverside Choir News"

    lv
    |> element("#layout-wizard")
    |> render_submit(%{
      layout: %{
        base: "default",
        name: "Club",
        header: "Riverside Choir News",
        logo_url: "https://example.org/logo.png",
        signature: "[Unsubscribe]({{ unsubscribe_link }})"
      }
    })

    [template] = Templates.get_project_templates(project.id)
    assert template.name == "Club"
    assert template.assigns["layout_header"] == "Riverside Choir News"
    assert_redirect(lv, Routes.template_path(conn, :edit, project.id, template.id))

    html =
      html_response(get(conn, Routes.template_path(conn, :edit, project.id, template.id)), 200)

    assert html =~ "Edit layout"
    assert html =~ "Riverside Choir News"
    assert html =~ "https://example.org/logo.png"
  end

  test "shows the content slots of an HTML layout", %{conn: conn, project: project} do
    {:ok, base} =
      Templates.create_template(project.id, %{
        "name" => "Plain HTML",
        "type" => "html",
        "html_body" =>
          ~s(<html><body><keila-content name="greeting">Hi</keila-content></body></html>)
      })

    {:ok, lv, html} =
      live(get(conn, Routes.layout_wizard_path(conn, :new, project.id, from: base.id)))

    assert html =~ "layout[slots][greeting]"
    refute html =~ "layout[header]"

    lv
    |> element("#layout-wizard")
    |> render_submit(%{layout: %{name: "Plain HTML 2", slots: %{greeting: "Dear members"}}})

    new = Enum.find(Templates.get_project_templates(project.id), &(&1.name == "Plain HTML 2"))
    assert new.html_body =~ "Dear members"
  end

  test "switching the base layout shows its fields", %{conn: conn, project: project} do
    {:ok, base} =
      Templates.create_template(project.id, %{
        "name" => "Plain HTML",
        "type" => "html",
        "html_body" => ~s(<keila-content name="greeting">Hi</keila-content>)
      })

    {:ok, lv, html} = live(get(conn, Routes.layout_wizard_path(conn, :new, project.id)))
    assert html =~ "layout[header]"

    html =
      lv
      |> element("#layout-wizard")
      |> render_change(%{layout: %{base: base.id, name: "Copy"}})

    assert html =~ "layout[slots][greeting]"
    refute html =~ "layout[header]"
  end

  test "shows errors", %{conn: conn, project: project} do
    {:ok, lv, _html} = live(get(conn, Routes.layout_wizard_path(conn, :new, project.id)))

    html =
      lv
      |> element("#layout-wizard")
      |> render_submit(%{layout: %{base: "default", name: "X", logo_url: "logo.png"}})

    assert html =~ "The logo must be a link starting with https://."
    assert Templates.get_project_templates(project.id) == []
  end
end
