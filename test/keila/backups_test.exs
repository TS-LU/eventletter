defmodule Keila.BackupsTest do
  use ExUnit.Case, async: true

  alias Keila.Backups

  @now ~U[2026-12-12 12:00:00Z]

  setup do
    dir = Path.join(System.tmp_dir!(), "backups-test-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    %{path: Path.join(dir, "status.json")}
  end

  defp write(path, map), do: File.write!(path, Jason.encode!(map))

  test "without a path the backups are not set up" do
    assert %{state: :not_configured, finished_at: nil} = Backups.status(@now, nil)
  end

  test "a missing or broken file is unknown", %{path: path} do
    assert %{state: :unknown} = Backups.status(@now, path)
    File.write!(path, "not json")
    assert %{state: :unknown} = Backups.status(@now, path)
    File.write!(path, "[1,2]")
    assert %{state: :unknown} = Backups.status(@now, path)
  end

  test "a recent run is ok", %{path: path} do
    write(path, %{
      "status" => "ok",
      "finished_at" => "2026-12-12T03:15:00Z",
      "database_bytes" => 1024,
      "uploads_bytes" => 2048,
      "message" => ""
    })

    assert %{state: :ok, database_bytes: 1024, uploads_bytes: 2048, message: nil} =
             Backups.status(@now, path)
  end

  test "an old run is stale", %{path: path} do
    write(path, %{"status" => "ok", "finished_at" => "2026-12-10T03:15:00Z"})
    assert %{state: :stale} = Backups.status(@now, path)
  end

  test "a failed run is failed with its message", %{path: path} do
    write(path, %{
      "status" => "failed",
      "finished_at" => "2026-12-12T03:15:00Z",
      "message" => "Dumping the database failed"
    })

    assert %{state: :failed, message: "Dumping the database failed"} = Backups.status(@now, path)
  end

  test "a file without a valid time or status is unknown", %{path: path} do
    write(path, %{"status" => "ok", "finished_at" => "yesterday"})
    assert %{state: :unknown} = Backups.status(@now, path)
    write(path, %{"status" => "maybe", "finished_at" => "2026-12-12T03:15:00Z"})
    assert %{state: :unknown} = Backups.status(@now, path)
  end

  test "values of the wrong type and long messages are cleaned", %{path: path} do
    write(path, %{
      "status" => "failed",
      "finished_at" => "2026-12-12T03:15:00Z",
      "database_bytes" => "big",
      "uploads_bytes" => -5,
      "message" => String.duplicate("x", 1000)
    })

    status = Backups.status(@now, path)
    assert status.database_bytes == nil
    assert status.uploads_bytes == nil
    assert String.length(status.message) == 300
  end
end
