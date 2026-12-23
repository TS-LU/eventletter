defmodule KeilaWeb.BackupDownloadControllerTest do
  use KeilaWeb.ConnCase
  @endpoint KeilaWeb.Endpoint

  alias Keila.{BackupDownload, TwoFactor}

  @header "age-encryption.org/v1\n"
  @name "eventletter-backup-2026-12-22-031500.tar.age"

  setup %{conn: conn} do
    {root, user} = with_seed()
    dir = Path.join(System.tmp_dir!(), "backup-page-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    status_file = Path.join(dir, "status.json")
    set_env("BACKUP_DOWNLOAD_DIR", dir)
    set_env("BACKUP_STATUS_FILE", status_file)
    on_exit(fn -> File.rm_rf!(dir) end)

    {admin_conn, _} = with_login_and_project(conn, user: root)
    {user_conn, _} = with_login_and_project(conn, user: user)

    %{conn: admin_conn, user_conn: user_conn, root: root, dir: dir, status_file: status_file}
  end

  defp set_env(name, value) do
    old = System.get_env(name)
    System.put_env(name, value)

    on_exit(fn ->
      if old, do: System.put_env(name, old), else: System.delete_env(name)
    end)
  end

  defp copy(dir, content \\ @header <> "secret bytes") do
    File.write!(Path.join(dir, @name), content)
    content
  end

  defp status(file, attrs) do
    base = %{"status" => "ok", "finished_at" => DateTime.to_iso8601(DateTime.utc_now())}
    File.write!(file, Jason.encode!(Map.merge(base, attrs)))
  end

  defp download(conn, step_up \\ %{"current_password" => @password}),
    do: post(conn, Routes.backup_path(conn, :download), %{"step_up" => step_up})

  defp page(conn), do: html_response(get(conn, Routes.backup_path(conn, :show)), 200)

  test "nothing is offered without a folder or a copy", %{conn: conn, status_file: file} do
    status(file, %{"download_copy" => "off"})
    body = page(conn)
    refute body =~ "backup-download"
    assert body =~ "This page only shows whether"

    System.delete_env("BACKUP_DOWNLOAD_DIR")
    refute page(conn) =~ "backup-download"
    assert html_response(download(conn), 404)
    assert BackupDownload.recent() == []
  end

  test "a copy that could not be made is named, without a form", %{conn: conn, status_file: file} do
    status(file, %{"download_copy" => "failed"})
    body = page(conn)
    assert body =~ "There is no copy to download"
    refute body =~ "backup-download-form"
  end

  test "the page warns and asks for the password", %{conn: conn, dir: dir, status_file: file} do
    status(file, %{"download_copy" => "ok"})
    copy(dir)
    body = page(conn)

    assert body =~ "backup-download-form"
    assert body =~ "SMTP passwords"
    assert body =~ "your password does not open the file"
    assert body =~ "step_up[current_password]"
    assert body =~ "No download yet."
    refute body =~ "step_up[code]"
    refute body =~ "older than the last backup"
    refute body =~ "This page only shows whether"

    status(file, %{"download_copy" => "failed"})
    assert page(conn) =~ "older than the last backup"
  end

  test "the right password gives the file and a log entry", %{conn: conn, dir: dir, root: root} do
    content = copy(dir)
    result = download(conn)

    assert response(result, 200) == content
    assert get_resp_header(result, "cache-control") == ["no-store"]
    assert [disposition] = get_resp_header(result, "content-disposition")
    assert disposition =~ "attachment"
    assert disposition =~ @name

    assert [%{result: "downloaded", user_id: id}] = BackupDownload.recent()
    assert id == root.id
    assert [%{args: %{"kind" => "backup_downloaded"}}] = Keila.Repo.all(Oban.Job)
    assert page(conn) =~ root.email
  end

  test "a wrong or missing password gives no file", %{conn: conn, dir: dir} do
    copy(dir)

    for step_up <- [%{"current_password" => "wrong-password-123"}, %{}] do
      result = download(conn, step_up)
      body = html_response(result, 400)
      assert body =~ "The password is not correct."
      refute body =~ "secret bytes"
      assert get_resp_header(result, "content-disposition") == []
    end

    assert [%{result: "refused"}, %{result: "refused"}] = BackupDownload.recent()
    assert Keila.Repo.all(Oban.Job) == []
  end

  test "attempts after the lock are not written down", %{conn: conn, dir: dir} do
    copy(dir)
    wrong = %{"current_password" => "wrong-password-123"}
    for _ <- 1..10, do: assert(html_response(download(conn, wrong), 400))

    body = html_response(download(conn, wrong), 400)
    assert body =~ "Too many attempts"
    assert Keila.Repo.aggregate(Keila.BackupDownload.LogEntry, :count) == 10
  end

  test "with two-factor sign-in the code is needed too", %{conn: conn, dir: dir, root: root} do
    content = copy(dir)
    now = DateTime.truncate(DateTime.utc_now(), :second)
    {:ok, %{id: setup_id, secret: secret}} = TwoFactor.start_setup(root.id)
    code = NimbleTOTP.verification_code(secret, time: now)
    {:ok, [recovery_code | _]} = TwoFactor.confirm_setup(root.id, setup_id, code, now)

    assert page(conn) =~ "step_up[code]"
    assert html_response(download(conn), 400)

    result = download(conn, %{"current_password" => @password, "code" => recovery_code})
    assert response(result, 200) == content
  end

  test "the fourth download within an hour is refused", %{conn: conn, dir: dir} do
    copy(dir)
    for _ <- 1..3, do: assert(response(download(conn), 200))

    result = download(conn)
    body = html_response(result, 429)
    assert body =~ "The limit of 3 downloads per hour is reached"
    refute body =~ "backup-download-form"
    assert get_resp_header(result, "content-disposition") == []
  end

  test "only administrators download", %{user_conn: conn, dir: dir} do
    copy(dir)
    assert_error_sent 404, fn -> download(conn) end
    assert BackupDownload.recent() == []
  end

  test "the demo instance locks the download" do
    assert Keila.Demo.locked?("POST", ["admin", "backups", "download"])
  end

  # The whole way with invented data: the script encrypts for a new key, the
  # application hands the file out, and the private key opens it again. CI
  # installs age; without it the test is left out on other machines.
  if !System.get_env("CI") &&
       !(System.find_executable("age") && System.find_executable("age-keygen")) do
    @tag :skip
  end

  test "from the backup script to the decrypted files", %{conn: conn, dir: dir} do
    work = Path.join(dir, "work")
    for folder <- ~w[bin data/uploads restored], do: File.mkdir_p!(Path.join(work, folder))
    File.write!(Path.join(work, "data/uploads/invented.txt"), "invented upload")

    # Stands in for "docker compose exec -T <service> <command>".
    docker = Path.join(work, "bin/docker")

    File.write!(docker, """
    #!/bin/sh
    service="$4"
    shift 4
    if [ "$service" = db ]; then echo "invented dump"; else exec "$@"; fi
    """)

    File.chmod!(docker, 0o755)

    identity = Path.join(work, "identity.txt")
    {_, 0} = System.cmd("age-keygen", ["-o", identity], stderr_to_stdout: true)
    {public_key, 0} = System.cmd("age-keygen", ["-y", identity])
    File.write!(Path.join(work, "recipients.txt"), public_key)

    env = [
      {"PATH", Path.join(work, "bin") <> ":" <> System.get_env("PATH")},
      {"BACKUP_DIR", Path.join(work, "backups")},
      {"BACKUP_STATUS_FILE", Path.join(work, "status/status.json")},
      {"BACKUP_DOWNLOAD_DIR", Path.join(work, "download")},
      {"BACKUP_RECIPIENTS_FILE", Path.join(work, "recipients.txt")},
      {"UPLOADS_PATH", Path.join(work, "data/uploads")},
      {"SNAPSHOT_DIR", Path.join(work, "snapshot")}
    ]

    script = Path.expand("../../../ops/backup.sh", __DIR__)
    assert {output, 0} = System.cmd("bash", [script], env: env, stderr_to_stdout: true)
    assert output =~ "Backup done"

    System.put_env("BACKUP_DOWNLOAD_DIR", Path.join(work, "download"))
    System.put_env("BACKUP_STATUS_FILE", Path.join(work, "status/status.json"))
    downloaded = response(download(conn), 200)
    refute downloaded =~ "invented"

    encrypted = Path.join(work, "downloaded.tar.age")
    archive = Path.join(work, "downloaded.tar")
    File.write!(encrypted, downloaded)
    assert {_, 0} = System.cmd("age", ["-d", "-i", identity, "-o", archive, encrypted])

    restored = Path.join(work, "restored")
    assert {_, 0} = System.cmd("tar", ["xf", archive, "-C", restored])
    assert [dump] = Path.wildcard(Path.join(restored, "database-*.dump"))
    assert File.read!(dump) == "invented dump\n"
    assert [uploads] = Path.wildcard(Path.join(restored, "uploads-*.tar.gz"))
    assert {listing, 0} = System.cmd("tar", ["tzf", uploads])
    assert listing =~ "uploads/invented.txt"
  end
end
