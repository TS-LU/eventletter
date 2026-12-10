defmodule Keila.Repo.Migrations.EventsAddAccessCodeTextAttachments do
  use Ecto.Migration

  def change do
    alter table("events_events") do
      add :invitation_text, :text
      add :access_code, :string
    end

    create table("events_attachments") do
      add :project_id, references("projects", on_delete: :delete_all), null: false
      add :event_id, references("events_events", on_delete: :delete_all), null: false
      add :filename, :string, null: false
      add :content_type, :string, null: false
      add :byte_size, :integer, null: false
      add :data, :binary, null: false

      timestamps()
    end

    create index("events_attachments", [:event_id])

    # Lets the delivery worker find the event of a message quickly.
    create index("events_notifications", [:message_id])
  end
end
