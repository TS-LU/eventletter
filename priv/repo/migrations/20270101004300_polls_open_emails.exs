defmodule Keila.Repo.Migrations.PollsOpenEmails do
  use Ecto.Migration

  # Emails to people who answered an open date poll: which message belongs to
  # which answer, and how many emails an address got lately.

  def change do
    create table(:poll_open_notifications) do
      add :response_id, references(:poll_open_responses, on_delete: :delete_all), null: false
      add :message_id, references(:messages, on_delete: :nilify_all)
      add :kind, :smallint, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:poll_open_notifications, [:response_id, :kind])
    create index(:poll_open_notifications, [:message_id])

    create table(:poll_open_sends) do
      add :project_id, references(:projects, on_delete: :delete_all), null: false
      add :poll_id, references(:polls, on_delete: :delete_all), null: false
      add :email_hash, :binary, null: false
      add :inserted_at, :utc_datetime, null: false
    end

    create index(:poll_open_sends, [:email_hash, :inserted_at])
    create index(:poll_open_sends, [:inserted_at])
    create index(:poll_open_sends, [:project_id])
    create index(:poll_open_sends, [:poll_id])
  end
end
