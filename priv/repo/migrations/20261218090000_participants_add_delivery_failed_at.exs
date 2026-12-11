defmodule Keila.Repo.Migrations.ParticipantsAddDeliveryFailedAt do
  use Ecto.Migration

  # Set by an organiser who learned that the emails do not reach a person,
  # with the id of the user who set it.
  def change do
    alter table(:events_participants) do
      add :delivery_failed_at, :utc_datetime
      add :delivery_failed_by, :string
    end

    alter table(:poll_participants) do
      add :delivery_failed_at, :utc_datetime
      add :delivery_failed_by, :string
    end
  end
end
