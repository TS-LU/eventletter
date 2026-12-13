defmodule Keila.Exports.LogEntry do
  @moduledoc """
  One line of the export log (ADR 0025): who exported a list with personal
  data, or who changed the level of exports. It holds no content.
  """
  use Keila.Schema

  schema "export_log" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:user_email, :string)
    field(:action, :string)
    field(:subject, :string)
    field(:subject_id, :string)
    field(:purpose, :string)
    field(:row_count, :integer)
    field(:old_level, :string)
    field(:new_level, :string)

    timestamps(updated_at: false)
  end
end
