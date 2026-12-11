defmodule Keila.Repo.Migrations.LoginThrottlesCreate do
  use Ecto.Migration

  def change do
    create table(:login_throttles) do
      add :key, :string, null: false
      add :failures, :integer, null: false, default: 0
      add :locks, :integer, null: false, default: 0
      add :window_start, :utc_datetime, null: false
      add :locked_until, :utc_datetime
      add :notified_at, :utc_datetime
    end

    create unique_index(:login_throttles, [:key])
  end
end
