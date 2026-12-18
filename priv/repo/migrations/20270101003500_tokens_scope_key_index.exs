defmodule Keila.Repo.Migrations.TokensScopeKeyIndex do
  use Ecto.Migration

  # Every signed-in request and every API request looks a token up by both.
  def change do
    create index(:tokens, [:scope, :key])
  end
end
