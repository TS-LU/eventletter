defmodule Keila.Repo.Migrations.AddMcpConnections do
  use Ecto.Migration

  # AI assistants that a person connected to a project by signing in (ADR 0042).
  # Their tokens are in the table of all tokens.
  def change do
    create table(:mcp_connections) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :project_id, references(:projects, on_delete: :delete_all), null: false
      add :client_id, :text, null: false
      add :client_name, :text, null: false
      add :last_used_at, :utc_datetime
      add :expires_at, :utc_datetime, null: false

      timestamps(updated_at: false)
    end

    create index(:mcp_connections, [:user_id])
    create index(:mcp_connections, [:project_id])
  end
end
