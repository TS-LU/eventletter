defmodule Keila.Repo.Migrations.ExportLevelsAndLog do
  use Ecto.Migration

  # Level of exports and days in the trash per project, and the log of exports
  # with personal data (ADR 0025). Empty means "as the instance says".
  def change do
    alter table("project_settings") do
      add :export_level, :string
      add :trash_days, :integer
    end

    create table("export_log") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :user_id, references("users", on_delete: :nilify_all)
      add :user_email, :string
      add :action, :string, null: false
      add :subject, :string
      add :subject_id, :string
      add :purpose, :string
      add :row_count, :integer
      add :old_level, :string
      add :new_level, :string

      timestamps(updated_at: false)
    end

    create index("export_log", [:project_id, :inserted_at])
  end
end
