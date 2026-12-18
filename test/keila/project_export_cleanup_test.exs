defmodule Keila.ProjectExportCleanupTest do
  use ExUnit.Case, async: true

  alias Keila.ProjectExport

  @moduletag :tmp_dir

  defp folder!(tmp, name, age_seconds) do
    path = Path.join(tmp, name)
    File.mkdir_p!(Path.join(path, "content"))
    File.write!(Path.join([path, "content", "contacts.csv"]), "email")
    File.touch!(path, System.os_time(:second) - age_seconds)
    path
  end

  test "removes only export folders older than one hour", %{tmp_dir: tmp} do
    old = folder!(tmp, "eventletter-export-old", 2 * 3600)
    recent = folder!(tmp, "eventletter-export-recent", 60)
    other = folder!(tmp, "something-else", 2 * 3600)

    assert :ok = ProjectExport.remove_stale_folders(tmp)

    refute File.exists?(old)
    assert File.exists?(recent)
    assert File.exists?(other)
  end

  test "the follow-up sweep affects only folders present at startup", %{tmp_dir: tmp} do
    old = folder!(tmp, "eventletter-export-orphan", 60)
    names = File.ls!(tmp)
    ProjectExport.remove_stale_folders(tmp)
    assert File.exists?(old)
    File.touch!(old, System.os_time(:second) - 3700)
    active = folder!(tmp, "eventletter-export-running", 3700)
    assert :ok = ProjectExport.retry_cleanup(tmp, names)
    refute File.exists?(old)
    assert File.exists?(active)
  end

  test "a missing folder is no error" do
    assert :ok = ProjectExport.remove_stale_folders("/does/not/exist")
  end
end
