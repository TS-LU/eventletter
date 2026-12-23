defmodule Keila.Repo.Migrations.PollsAddAllowMaybe do
  use Ecto.Migration

  # Date polls can do without the answer "if need be". Existing polls keep it.
  def change do
    alter table(:polls) do
      add :allow_maybe, :boolean, null: false, default: true
    end
  end
end
