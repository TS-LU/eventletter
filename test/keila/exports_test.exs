defmodule Keila.ExportsTest do
  # The level of the instance is application config, so not async.
  use Keila.DataCase, async: false

  alias Keila.Exports
  alias Keila.ProjectSettings

  import Keila.ExportHelpers

  setup do
    %{project: insert!(:project, group: insert!(:group)), user: insert!(:user)}
  end

  test "without a setting the level is numbers only", %{project: project} do
    instance_exports(nil)
    assert Exports.level(project.id) == :summary
    refute Exports.lists?(project.id)
  end

  test "an unknown value of the instance closes exports", %{project: project} do
    instance_exports("everything")
    assert Exports.level(project.id) == :off
  end

  test "a project can be stricter than the instance", %{project: project} do
    instance_exports("full")
    assert Exports.lists?(project.id)
    assert {:ok, _} = ProjectSettings.update(project.id, %{"export_level" => "off"})
    assert Exports.level(project.id) == :off
  end

  test "a project cannot be looser than the instance", %{project: project} do
    instance_exports("summary")
    assert {:error, changeset} = ProjectSettings.update(project.id, %{"export_level" => "full"})
    assert [export_level: _] = changeset.errors
  end

  test "an earlier setting never outlives a stricter instance", %{project: project} do
    instance_exports("full")
    assert {:ok, _} = ProjectSettings.update(project.id, %{"export_level" => "full"})
    instance_exports("summary")
    assert Exports.level(project.id) == :summary
  end

  test "the log names who exported what and why", %{project: project, user: user} do
    :ok =
      Exports.log_export(project.id, user, %{
        subject: "event_participants",
        subject_id: "1",
        purpose: "proof"
      })

    assert [entry] = Exports.list_log(project.id)
    assert entry.action == "export"
    assert entry.user_email == user.email
    assert entry.purpose == "proof"
  end

  test "trash days of a project stay within the instance", %{project: project} do
    assert Keila.Trash.retention_days(project.id) == 30
    assert {:error, _} = ProjectSettings.update(project.id, %{"trash_days" => "31"})
    assert {:ok, _} = ProjectSettings.update(project.id, %{"trash_days" => "7"})
    assert Keila.Trash.retention_days(project.id) == 7
  end

  test "a deleted item expires after the days of its project", %{project: project} do
    {:ok, _} = ProjectSettings.update(project.id, %{"trash_days" => "7"})
    contact = insert!(:contact, project_id: project.id)
    :ok = Keila.Contacts.delete_contact(contact.id)

    assert [entry] = Repo.all(Keila.Trash.Entry)
    assert NaiveDateTime.diff(entry.expires_at, entry.deleted_at, :day) == 7
  end
end
