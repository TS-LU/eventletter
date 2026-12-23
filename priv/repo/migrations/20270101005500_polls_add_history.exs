defmodule Keila.Repo.Migrations.PollsAddHistory do
  use Ecto.Migration

  def change do
    # What organisers changed on a poll. Nothing about answers.
    create table(:poll_history_entries) do
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :user_id, references(:users, on_delete: :nilify_all)
      add :action, :string, null: false
      add :details, :map, null: false, default: %{}

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create index(:poll_history_entries, [:poll_id, :inserted_at])
    create index(:poll_history_entries, [:user_id])
    create index(:poll_history_entries, [:inserted_at])
  end
end
