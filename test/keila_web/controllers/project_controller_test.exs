defmodule KeilaWeb.ProjectControllerTest do
  use KeilaWeb.ConnCase

  import Ecto.Query
  alias Keila.Repo

  @tag :project_controller
  test "shows project form", %{conn: conn} do
    conn =
      conn
      |> with_login()
      |> get(Routes.project_path(conn, :new))

    assert html_response(conn, 200) =~ ~r{New Project\s*</h1>}
  end

  @tag :project_controller
  test "project form requires project name", %{conn: conn} do
    conn =
      conn
      |> with_login()
      |> post(Routes.project_path(conn, :post_new))

    assert html_response(conn, 400) =~ ~r{New Project\s*</h1>}
  end

  @tag :project_controller
  test "project form creates new project", %{conn: conn} do
    conn =
      conn
      |> with_login()
      |> post(
        Routes.project_path(conn, :post_new),
        %{project: %{name: "My Project"}, purposes: ["none"]}
      )

    redirected_path = redirected_to(conn, 302)
    assert redirected_path =~ ~r{/projects/(.*)$}

    conn =
      conn
      |> recycle()
      |> get(redirected_path)

    assert html_response(conn, 200) =~ ~r{My Project\s*</h1>}
  end

  @tag :project_controller
  test "the purpose of the organisation must be answered", %{conn: conn} do
    conn = with_login(conn)
    path = Routes.project_path(conn, :post_new)

    # No answer, and "none" together with a purpose, create nothing.
    assert conn |> post(path, %{project: %{name: "No answer"}}) |> html_response(400) =~
             "Please answer this question"

    assert conn
           |> recycle()
           |> post(path, %{project: %{name: "Both"}, purposes: ["none", "political"]})
           |> html_response(400) =~ "Please answer this question"

    assert Repo.all(from(p in Keila.Projects.Project, where: p.name in ["No answer", "Both"])) ==
             []
  end

  @tag :project_controller
  test "the answer is saved and logged", %{conn: conn} do
    conn =
      conn
      |> with_login()
      |> post(Routes.project_path(conn, :post_new), %{
        project: %{name: "Party"},
        purposes: ["political", "trade_union"]
      })

    assert redirected_to(conn, 302) =~ ~r{/projects/}
    project = Repo.one!(from(p in Keila.Projects.Project, where: p.name == "Party"))

    settings = Keila.ProjectSettings.get_or_new(project.id)
    assert settings.organisation_purposes == ["political", "trade_union"]
    assert settings.purpose_set_at
    assert Keila.Privacy.art9_required?(settings)

    assert [%{action: "purposes", old_value: nil, new_value: "political,trade_union"}] =
             Keila.Privacy.list_log(project.id)
  end

  @tag :project_controller
  test "the list shows a card with figures for each project", %{conn: conn} do
    conn =
      conn
      |> with_login()
      |> post(
        Routes.project_path(conn, :post_new),
        %{project: %{name: "My Project"}, purposes: ["none"]}
      )

    html = conn |> recycle() |> get(Routes.project_path(conn, :index)) |> html_response(200)

    assert html =~ "project-card__initial"
    assert html =~ "My Project"
    assert html =~ "None planned"
    assert html =~ "project-card--new"
  end

  @tag :project_controller
  test "deleting a project requires confirmation", %{conn: conn} do
    conn = with_login(conn)

    {:ok, project} = Keila.Projects.create_project(conn.assigns.current_user.id, params(:project))

    conn = put(conn, Routes.project_path(conn, :post_delete, project.id, project: %{}))
    assert html_response(conn, 400)
    assert project == Keila.Projects.get_project(project.id)

    conn =
      put(
        conn,
        Routes.project_path(conn, :post_delete, project.id,
          project: %{delete_confirmation: project.name}
        )
      )

    assert redirected_to(conn, 302) =~ Routes.project_path(conn, :index)
    assert nil == Keila.Projects.get_project(project.id)
  end

  @tag :project_controller
  test "only authorized users can access a project", %{conn: conn} do
    conn = with_login(conn)

    {:ok, project} = Keila.Projects.create_project(conn.assigns.current_user.id, params(:project))

    conn = get(conn, Routes.project_path(conn, :show, project.id))
    assert html_response(conn, 200) =~ ~r{#{project.name}\s*</h1>}

    other_user = insert!(:activated_user)

    conn = with_login(conn, user: other_user)

    assert_error_sent 404, fn ->
      get(conn, Routes.project_path(conn, :show, project.id))
    end
  end
end
