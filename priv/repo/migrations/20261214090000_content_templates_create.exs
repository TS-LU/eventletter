defmodule Keila.Repo.Migrations.ContentTemplatesCreate do
  use Ecto.Migration

  # Content templates (ADR 0010). Only adds a new table; existing Keila
  # tables are not changed.

  def change do
    create table("content_templates") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :kind, :string, null: false
      add :name, :string, null: false
      add :description, :text
      add :payload, :map, null: false, default: %{}

      timestamps(type: :utc_datetime)
    end

    create index("content_templates", [:project_id, :kind])
  end
end
