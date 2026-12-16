defmodule Keila.Repo.Migrations.OperationsAddSendingHold do
  use Ecto.Migration

  # Eventletter: whether sending is held (ADR 0036). One row at most.
  def change do
    create table(:operations_sending) do
      add :held, :boolean, null: false, default: false
      add :reason, :string
      add :since, :utc_datetime
      add :set_by, :string
      # Campaigns that were due during a hold and wait for a decision.
      add :missed, :map, null: false, default: %{}
    end
  end
end
