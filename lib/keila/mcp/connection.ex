defmodule Keila.Mcp.Connection do
  @moduledoc "An AI assistant that a person connected to a project (ADR 0042)."
  use Keila.Schema, prefix: "mcpc"

  schema "mcp_connections" do
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    field(:client_id, :string)
    field(:client_name, :string)
    field(:last_used_at, :utc_datetime)
    field(:expires_at, :utc_datetime)

    timestamps(updated_at: false)
  end
end
