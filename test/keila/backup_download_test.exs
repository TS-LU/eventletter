defmodule Keila.BackupDownloadTest do
  use Keila.DataCase, async: false

  alias Keila.BackupDownload

  @now ~U[2026-12-22 12:00:00.000000Z]
  @header "age-encryption.org/v1\n"

  setup do
    {root, user} = with_seed()
    dir = Path.join(System.tmp_dir!(), "backup-download-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    %{root: root, user: user, dir: dir}
  end

  defp write(dir, name, content, mtime \\ nil) do
    path = Path.join(dir, name)
    File.write!(path, content)
    if mtime, do: File.touch!(path, mtime)
    path
  end

  test "without a folder nothing is set up", %{dir: dir} do
    assert BackupDownload.find_copy(nil) == :not_configured
    assert BackupDownload.find_copy(Path.join(dir, "missing")) == :not_configured
    assert BackupDownload.find_copy(dir) == :none
  end

  test "the newest copy is found", %{dir: dir} do
    write(dir, "eventletter-backup-2026-12-20-031500.tar.age", @header <> "old", 1_797_736_500)
    write(dir, "eventletter-backup-2026-12-21-031500.tar.age", @header <> "new", 1_797_822_900)

    assert {:ok, copy} = BackupDownload.find_copy(dir)
    assert copy.name == "eventletter-backup-2026-12-21-031500.tar.age"
    assert copy.size == byte_size(@header <> "new")
    assert copy.made_at == DateTime.from_unix!(1_797_822_900)
  end

  test "only an encrypted regular file with the name of the script counts", %{dir: dir} do
    write(dir, "database-2026-12-21-031500.dump", @header)
    write(dir, "eventletter-backup-2026-12-21-031500.tar", @header)
    write(dir, "eventletter-backup-2026-12-21-031501.tar.age", "not encrypted")
    write(dir, ".eventletter-backup.partial", @header)
    File.mkdir_p!(Path.join(dir, "eventletter-backup-2026-12-21-031502.tar.age"))
    target = write(dir, "elsewhere", @header)
    File.ln_s!(target, Path.join(dir, "eventletter-backup-2026-12-21-031503.tar.age"))

    assert BackupDownload.find_copy(dir) == :none
  end

  test "three downloads per hour for the whole instance", %{root: root, user: user} do
    assert :ok = BackupDownload.register(root, @now)
    assert :ok = BackupDownload.register(user, @now)
    assert :ok = BackupDownload.register(root, @now)
    assert {:error, :limit} = BackupDownload.register(user, @now)
    assert BackupDownload.limit_reached?(@now)

    # Refused attempts do not use up the limit.
    later = DateTime.add(@now, 3601)
    refute BackupDownload.limit_reached?(later)
    assert :ok = BackupDownload.register(user, later)

    assert [%{result: "downloaded"}, %{result: "limited"} | _] = BackupDownload.recent()
  end

  test "the log holds the account, the time and the result", %{root: root} do
    :ok = BackupDownload.log_refused(root, @now)

    assert [entry] = BackupDownload.recent()
    assert entry.user_id == root.id
    assert entry.user_email == root.email
    assert entry.result == "refused"
    assert entry.inserted_at == @now
  end

  test "many refused attempts do not push downloads off the page", %{root: root} do
    :ok = BackupDownload.register(root, @now)
    for n <- 1..12, do: :ok = BackupDownload.log_refused(root, DateTime.add(@now, n))

    assert length(BackupDownload.recent()) == 10
    assert List.last(BackupDownload.recent()).result == "downloaded"

    for n <- 1..12, do: :ok = BackupDownload.register(root, DateTime.add(@now, n * 3600))
    results = Enum.map(BackupDownload.recent(), & &1.result)
    assert Enum.count(results, &(&1 == "downloaded")) == 7
    assert Enum.count(results, &(&1 == "refused")) == 3
  end

  test "a download is announced to every administrator, a refusal is not", %{
    root: root,
    user: user
  } do
    :ok = BackupDownload.log_refused(user, @now)
    assert Repo.all(Oban.Job) == []

    :ok = BackupDownload.register(user, @now)

    assert [%{worker: "Keila.Operations.NoticeWorker", args: args} = job] = Repo.all(Oban.Job)
    assert args["user_id"] == root.id
    assert args["kind"] == "backup_downloaded"

    assert :ok = Keila.Operations.NoticeWorker.perform(%Oban.Job{args: job.args})

    assert_email_sent(fn email ->
      assert email.to == [{"", root.email}]
      assert email.subject == "The backup was downloaded"
      assert email.text_body =~ user.email
      assert email.text_body =~ "22.12.2026 12:00"
    end)
  end

  test "entries are deleted after twelve months", %{root: root} do
    :ok = BackupDownload.log_refused(root, ~U[2025-12-21 12:00:00.000000Z])
    :ok = BackupDownload.log_refused(root, ~U[2025-12-23 12:00:00.000000Z])

    assert BackupDownload.purge(@now) == 1
    assert [%{inserted_at: ~U[2025-12-23 12:00:00.000000Z]}] = BackupDownload.recent()
  end
end
