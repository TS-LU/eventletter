defmodule Keila.Repo.Migrations.PollsOpenAnswers do
  use Ecto.Migration

  # Open date polls. Answers of people who are not contacts have
  # tables of their own; `polls` and `poll_participants` stay as they are.

  def change do
    create table(:poll_open_settings) do
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :public_key, :text, null: false
      add :show_totals, :boolean, null: false, default: false
      add :retention_days, :integer, null: false, default: 30
      add :retention_reason, :text
      add :sensitive_answer, :smallint
      add :sensitive_answered_at, :utc_datetime
      add :sensitive_answered_by_id, references(:users, on_delete: :nilify_all)
      add :max_responses, :integer, null: false, default: 100
      add :first_response_at, :utc_datetime
      add :totals_hidden_at, :utc_datetime
      add :reported_count, :integer, null: false, default: 0
      add :final_count, :integer
      add :purged_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:poll_open_settings, [:poll_id])
    create unique_index(:poll_open_settings, [:public_key])
    create index(:poll_open_settings, [:sensitive_answered_by_id])

    create constraint(:poll_open_settings, :poll_open_settings_retention_days,
             check: "retention_days BETWEEN 0 AND 90"
           )

    create constraint(:poll_open_settings, :poll_open_settings_max_responses,
             check: "max_responses BETWEEN 1 AND 1000"
           )

    create table(:poll_open_responses) do
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :name, :string, size: 100, null: false
      add :email, :string
      add :wants_link, :boolean, null: false, default: false
      add :wants_date, :boolean, null: false, default: false
      add :email_confirmed_at, :utc_datetime
      add :link_key, :binary, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:poll_open_responses, [:poll_id])
    create index(:poll_open_responses, [:inserted_at], where: "email IS NOT NULL")
    create unique_index(:poll_open_responses, [:link_key])

    create table(:poll_open_votes) do
      add :response_id, references(:poll_open_responses, on_delete: :delete_all), null: false
      add :option_id, references(:poll_options, on_delete: :delete_all), null: false
      add :answer, :smallint, null: false
    end

    create unique_index(:poll_open_votes, [:response_id, :option_id])
    create index(:poll_open_votes, [:option_id])
  end
end
