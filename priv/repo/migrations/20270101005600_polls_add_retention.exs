defmodule Keila.Repo.Migrations.PollsAddRetention do
  use Ecto.Migration

  # Without NOT NULL: a poll in the trash from before the update has none of
  # these, and a project from before the update has no period.
  def change do
    alter table(:project_settings) do
      add :poll_retention_months, :integer
    end

    alter table(:polls) do
      add :answers_deleted_at, :utc_datetime
      add :final_counts, :map
    end
  end
end
