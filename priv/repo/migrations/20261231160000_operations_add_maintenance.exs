defmodule Keila.Repo.Migrations.OperationsAddMaintenance do
  use Ecto.Migration

  # Eventletter: whether the instance is in maintenance (ADR 0036). One row at most.
  def change do
    create table(:operations_maintenance) do
      add :enabled, :boolean, null: false, default: false
      add :message, :string
      add :retry_after_seconds, :integer, null: false, default: 600
      add :since, :utc_datetime
      add :set_by, :string
    end
  end
end
