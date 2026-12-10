defmodule KeilaWeb.EventTemplateControllerTest do
  use KeilaWeb.ConnCase

  import Keila.EventsTestHelper

  alias Keila.ContentTemplates
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    %{conn: conn, project: project}
  end

  test "create, edit, use and delete an event template", %{conn: conn, project: project} do
    assert html_response(get(conn, Routes.event_template_path(conn, :new, project.id)), 200) =~
             "New event template"

    conn =
      post(conn, Routes.event_template_path(conn, :create, project.id),
        event_template: %{
          name: "Committee",
          payload: %{title: "Committee meeting", start_time: "20:00", duration_minutes: "90"}
        }
      )

    [template] = ContentTemplates.list_project_templates(project.id, :event)
    assert redirected_to(conn) == Routes.event_template_path(conn, :edit, project.id, template.id)

    html = html_response(get(recycle(conn), redirected_to(conn)), 200)
    assert html =~ "Committee meeting"

    conn =
      put(recycle(conn), Routes.event_template_path(conn, :update, project.id, template.id),
        event_template: %{name: "Board", payload: %{title: "Board meeting", start_time: "19:00"}}
      )

    assert redirected_to(conn) == Routes.event_template_path(conn, :index, project.id)
    index = html_response(get(recycle(conn), redirected_to(conn)), 200)
    assert index =~ "Board meeting"

    conn =
      post(
        recycle(conn),
        Routes.event_template_path(conn, :create_event, project.id, template.id),
        date: "2027-05-04"
      )

    [event] = Keila.Events.get_project_events(project.id)
    assert redirected_to(conn) == Routes.event_path(conn, :show, project.id, event.id)
    assert event.title == "Board meeting"

    conn =
      delete(recycle(conn), Routes.event_template_path(conn, :delete, project.id, template.id))

    assert redirected_to(conn) == Routes.event_template_path(conn, :index, project.id)
    assert ContentTemplates.list_project_templates(project.id, :event) == []
  end

  test "save an event as template from its page", %{conn: conn, project: project} do
    {event, _} = published_event!(project, 1)

    show = html_response(get(conn, Routes.event_path(conn, :show, project.id, event.id)), 200)
    assert show =~ "Save as template"

    conn =
      post(recycle(conn), Routes.event_template_path(conn, :from_event, project.id, event.id))

    [template] = ContentTemplates.list_project_templates(project.id, :event)
    assert template.name == "Monthly meeting"
    assert redirected_to(conn) == Routes.event_template_path(conn, :edit, project.id, template.id)
  end

  test "campaign templates are not reachable as event templates", %{conn: conn, project: project} do
    {:ok, template} = ContentTemplates.create_template(project.id, %{"name" => "Campaign"})

    assert_raise KeilaWeb.NotFoundError, fn ->
      get(conn, Routes.event_template_path(conn, :edit, project.id, template.id))
    end
  end
end
