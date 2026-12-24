defmodule Keila.Privacy.LogEntry do
  @moduledoc """
  One line of the privacy log (ADR 0032): who changed the purpose of the
  organisation, the retention period or the access of AI assistants to names
  (ADR 0043) of a project, and when. It holds no
  personal data of participants.
  """
  use Keila.Schema

  schema "privacy_log" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    field(:user_email, :string)
    field(:action, :string)
    field(:old_value, :string)
    field(:new_value, :string)

    timestamps(updated_at: false)
  end
end
