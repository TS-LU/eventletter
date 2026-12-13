defmodule Keila.Repo.Migrations.EventsRegistrationLimitsAndPrivacy do
  use Ecto.Migration

  # Open registration (ADR 0031): a record of the emails sent, so that the
  # limits also count registrations that are confirmed or deleted, and the
  # fields of a project that the public form names.

  def change do
    create table("events_registration_sends") do
      add :project_id, :integer, null: false
      add :event_id, :integer, null: false
      add :email_hash, :binary, null: false
      add :inserted_at, :utc_datetime, null: false
    end

    create index("events_registration_sends", [:email_hash, :inserted_at])
    create index("events_registration_sends", [:inserted_at])

    alter table("project_settings") do
      add :data_controller, :string
      add :privacy_url, :string
    end
  end
end
