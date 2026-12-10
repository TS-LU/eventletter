defmodule Keila.Repo.Migrations.CreateThemeSettings do
  use Ecto.Migration

  # Theme of a project (ADR 0004). Instance defaults come from environment
  # variables, so there is at most one row per project.
  def change do
    create table("theme_settings") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :name, :string
      add :accent_color, :string
      add :accent_dark_color, :string
      add :accent_text_color, :string
      add :heading_font, :string
      add :body_font, :string
      add :logo_data, :binary
      add :logo_content_type, :string

      timestamps()
    end

    create unique_index("theme_settings", [:project_id])
  end
end
