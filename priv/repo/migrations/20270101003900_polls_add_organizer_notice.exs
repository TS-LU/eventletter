defmodule Keila.Repo.Migrations.PollsAddOrganizerNotice do
  use Ecto.Migration

  def change do
    alter table(:polls) do
      add :notify_organizers, :boolean, null: false, default: false
      add :organizers_notified_at, :utc_datetime
    end

    alter table(:poll_participants) do
      add :notice_pending, :boolean, null: false, default: false
    end

    create index(:poll_participants, [:poll_id],
             where: "notice_pending",
             name: :poll_participants_notice_pending_index
           )

    # Anonymous polls get one mark for the whole poll instead.
    create table(:poll_notice_marks, primary_key: false) do
      add :poll_id, references(:polls, on_delete: :delete_all), primary_key: true
    end
  end
end
