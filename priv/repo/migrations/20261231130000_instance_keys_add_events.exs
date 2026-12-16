defmodule Keila.Repo.Migrations.InstanceKeysAddEvents do
  use Ecto.Migration

  # Eventletter: what happened with instance keys (ADR 0036). The keys
  # themselves are rows of "tokens" with the scope "instance_api".
  def change do
    create table(:instance_api_events) do
      # No foreign key: the entries stay when a key is revoked.
      add :token_id, :bigint
      add :key_hint, :string
      add :action, :string, null: false
      add :detail, :string
      add :count, :integer, null: false, default: 1
      add :inserted_at, :utc_datetime, null: false
    end

    create index(:instance_api_events, [:inserted_at])

    # Refused requests are one row per hour.
    create unique_index(:instance_api_events, [:inserted_at],
             where: "action = 'refused'",
             name: :instance_api_events_refused_per_hour
           )
  end
end
