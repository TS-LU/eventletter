defmodule KeilaWeb.BackupControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {root, user} = with_seed()
    path = Path.join(System.tmp_dir!(), "status-#{System.unique_integer([:positive])}.json")
    old = System.get_env("BACKUP_STATUS_FILE")
    System.put_env("BACKUP_STATUS_FILE", path)

    on_exit(fn ->
      File.rm(path)

      if old,
        do: System.put_env("BACKUP_STATUS_FILE", old),
        else: System.delete_env("BACKUP_STATUS_FILE")
    end)

    {admin_conn, _} = with_login_and_project(conn, user: root)
    {user_conn, _} = with_login_and_project(conn, user: user)
    %{admin_conn: admin_conn, user_conn: user_conn, path: path}
  end

  test "an administrator sees a failed run", %{admin_conn: conn, path: path} do
    File.write!(
      path,
      Jason.encode!(%{
        "status" => "failed",
        "finished_at" => "2026-12-12T03:15:00Z",
        "message" => "Dumping the <b>database</b> failed"
      })
    )

    body = html_response(get(conn, Routes.backup_path(conn, :show)), 200)
    assert body =~ "The last backup failed"
    assert body =~ "Dumping the &lt;b&gt;database&lt;/b&gt; failed"
  end

  test "an administrator sees the hint when there is no file", %{admin_conn: conn} do
    body = html_response(get(conn, Routes.backup_path(conn, :show)), 200)
    assert body =~ "No backup found yet"
  end

  test "an administrator sees the hint without the variable", %{admin_conn: conn} do
    System.delete_env("BACKUP_STATUS_FILE")
    body = html_response(get(conn, Routes.backup_path(conn, :show)), 200)
    assert body =~ "Backups are not set up"
  end

  test "a normal user gets not found", %{user_conn: conn} do
    assert_error_sent 404, fn -> get(conn, Routes.backup_path(conn, :show)) end
  end

  test "the page is in the menu of administrators", %{admin_conn: conn} do
    body = html_response(get(conn, Routes.backup_path(conn, :show)), 200)
    assert body =~ ~s(href="#{Routes.backup_path(conn, :show)}")
  end
end
