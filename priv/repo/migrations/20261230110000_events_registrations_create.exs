defmodule Keila.Repo.Migrations.EventsRegistrationsCreate do
  use Ecto.Migration

  # Open registration (ADR 0031): registrations waiting for the confirmation
  # by email. Only a new table; the token is stored as a hash.

  def change do
    create table("events_registrations") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :event_id, references("events_events", on_delete: :delete_all), null: false
      add :email, :string, null: false
      add :first_name, :string
      add :last_name, :string
      add :guest_count, :integer, null: false, default: 0
      add :token_hash, :binary, null: false
      add :expires_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index("events_registrations", [:token_hash])
    create index("events_registrations", [:event_id, :email])
  end
end
