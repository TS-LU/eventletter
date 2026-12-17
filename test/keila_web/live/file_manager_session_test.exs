defmodule KeilaWeb.FileManagerSessionTest do
  @moduledoc """
  Events of a live component do not pass the hooks of its page, so the file
  library checks the browser session itself (ADR 0028).
  """

  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint
  import Ecto.Query
  import Phoenix.LiveViewTest

  alias Keila.{Auth, Files}

  @picture "assets/static/images/pixel.gif"
  @library "form[phx-submit=upload]"

  setup %{conn: conn} do
    {_root, user} = with_seed()
    {conn, project} = with_login_and_project(conn, user: user)
    campaign = insert!(:mailings_campaign, project_id: project.id)
    {:ok, file} = Files.store_file(project.id, @picture, filename: "a.gif", type: "image/gif")
    path = "/projects/#{project.id}/campaigns/#{campaign.id}"

    {:ok, conn: conn, user: user, project: project, stored: file, path: path}
  end

  defp delete_in(view, file),
    do: view |> element("button[phx-value-id='#{file.uuid}']") |> render_click()

  defp choose_picture(view) do
    upload =
      file_input(view, @library, :files, [
        %{name: "b.gif", content: File.read!(@picture), type: "image/gif"}
      ])

    render_upload(upload, "b.gif")
  end

  defp submit(view), do: view |> element(@library) |> render_submit()

  defp count(project),
    do: length(Files.get_project_files(project.id, paginate: [page_size: 50]).data)

  defp revoke(:signed_out, %{conn: conn}),
    do: Auth.find_and_delete_token(get_session(conn, :token), "web.session")

  defp revoke(:expired, %{user: user}) do
    from(t in Auth.Token, where: t.user_id == ^user.id and t.scope == "web.session")
    |> Keila.Repo.update_all(set: [expires_at: ~U[2000-01-01 00:00:00Z]])
  end

  defp revoke(:new_password, %{user: user}),
    do: {:ok, _} = Auth.update_user_password(user.id, %{"password" => "AnotherPassword123"})

  test "an open editor stores and deletes files", %{conn: conn, path: path} = context do
    {:ok, view, _html} = live(conn, path)

    choose_picture(view)
    submit(view)
    assert count(context.project) == 2

    delete_in(view, context.stored)
    refute Files.get_file(context.stored.uuid)
  end

  test "deleting the only file of the last page shows the page before",
       %{conn: conn, path: path} = context do
    for i <- 1..4 do
      {:ok, _} =
        Files.store_file(context.project.id, @picture, filename: "#{i}.gif", type: "image/gif")
    end

    {:ok, view, _html} = live(conn, path)
    html = view |> element("a.button[phx-value-page='1']", "2") |> render_click()
    [last] = Files.get_project_files(context.project.id, paginate: [page_size: 4, page: 1]).data
    assert html =~ last.uuid

    html = delete_in(view, last)
    assert html =~ "phx-value-id"
  end

  for revocation <- [:signed_out, :expired, :new_password] do
    test "after #{revocation} an open editor neither deletes nor stores a file",
         %{conn: conn, path: path} = context do
      {:ok, deleting, _html} = live(conn, path)
      {:ok, storing, _html} = live(conn, path)
      choose_picture(storing)
      revoke(unquote(revocation), context)

      delete_in(deleting, context.stored)
      assert_redirect(deleting, "/auth/login")

      submit(storing)
      assert_redirect(storing, "/auth/login")

      assert Files.get_file(context.stored.uuid)
      assert count(context.project) == 1
    end
  end

  test "another sign-in keeps working", %{user: user, path: path} = context do
    {:ok, view, _html} = live(with_login(build_conn(), user: user), path)
    revoke(:signed_out, context)

    delete_in(view, context.stored)
    refute Files.get_file(context.stored.uuid)
  end
end
