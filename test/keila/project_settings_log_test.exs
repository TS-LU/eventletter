defmodule Keila.ProjectSettingsLogTest do
  use Keila.DataCase, async: true

  alias Keila.{Privacy, ProjectSettings}

  setup do
    {_root, user} = with_seed()
    {:ok, project} = Keila.Projects.create_project(user.id, params(:project))
    %{project: project}
  end

  test "a setting is not stored when its log entry fails", %{project: project} do
    before = ProjectSettings.get_or_new(project.id).retention_months
    unknown = %{id: 2_000_000_000, email: "nobody@example.org"}

    assert_raise Ecto.ChangeError, fn ->
      Privacy.save(project.id, %{"retention_months" => "2"}, unknown)
    end

    assert ProjectSettings.get_or_new(project.id).retention_months == before
  end
end
