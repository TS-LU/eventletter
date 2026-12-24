defmodule Keila.Mcp.Retrieval do
  @moduledoc """
  One call of an AI assistant that returned names (ADR 0043): who, when, with
  which tool and how many people, without the names.
  """
  use Keila.Schema, prefix: "mcpr"

  schema "mcp_retrievals" do
    belongs_to(:project, Keila.Projects.Project, type: Keila.Projects.Project.Id)
    belongs_to(:user, Keila.Auth.User, type: Keila.Auth.User.Id)
    # The id of the connection or API key
    field(:access, :string)
    field(:tool, :string)
    field(:people, :integer)

    timestamps(updated_at: false)
  end
end
