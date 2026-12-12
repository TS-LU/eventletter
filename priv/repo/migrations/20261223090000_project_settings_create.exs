defmodule Keila.Repo.Migrations.ProjectSettingsCreate do
  use Ecto.Migration

  # Settings of a project that Keila's own tables do not hold (ADR 0019).
  # One row per project; an empty column means "use the default".
  def change do
    create table("project_settings") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :language, :string
      add :signature, :text
      add :footer_text, :string

      timestamps()
    end

    create unique_index("project_settings", [:project_id])
  end
end
