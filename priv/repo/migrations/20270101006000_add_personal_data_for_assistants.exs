defmodule Keila.Repo.Migrations.AddPersonalDataForAssistants do
  use Ecto.Migration

  # Names and answers for AI assistants (ADR 0043): the switch of a project, and
  # who retrieved how many people when.
  def change do
    alter table(:project_settings) do
      add :assistant_provider, :string
      add :assistant_personal_since, :utc_datetime
    end

    create table(:mcp_retrievals) do
      add :project_id, references(:projects, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :nilify_all)
      add :access, :text, null: false
      add :tool, :text, null: false
      add :people, :integer, null: false

      timestamps(updated_at: false)
    end

    create index(:mcp_retrievals, [:project_id, :inserted_at])
    create index(:mcp_retrievals, [:user_id])
  end
end
