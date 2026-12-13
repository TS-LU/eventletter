defmodule Keila.Repo.Migrations.ProjectRolesCreate do
  use Ecto.Migration

  # Role of a member within a project (ADR 0028). A member without a row is
  # responsible, which is what every member could do before.
  def change do
    create table("project_roles", primary_key: false) do
      add :project_id, references("projects", on_delete: :delete_all),
        null: false,
        primary_key: true

      add :user_id, references("users", on_delete: :delete_all), null: false, primary_key: true
      add :role, :string, null: false

      timestamps()
    end
  end
end
