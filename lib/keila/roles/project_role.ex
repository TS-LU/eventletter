defmodule Keila.Roles.ProjectRole do
  @moduledoc "The role of a member who is not responsible for a project (ADR 0028)."
  use Ecto.Schema

  @timestamps_opts [type: :utc_datetime]
  @primary_key false
  schema "project_roles" do
    field(:project_id, Keila.Projects.Project.Id, primary_key: true)
    field(:user_id, Keila.Auth.User.Id, primary_key: true)
    field(:role, Ecto.Enum, values: [:editor, :helper, :reader])

    timestamps()
  end
end
