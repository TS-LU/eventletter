defmodule Keila.Repo.Migrations.EventsRegistrationMessage do
  use Ecto.Migration

  def change do
    alter table("events_registrations") do
      add :message_id, references("messages", on_delete: :nilify_all)
    end

    create index("events_registrations", [:message_id])
  end
end
