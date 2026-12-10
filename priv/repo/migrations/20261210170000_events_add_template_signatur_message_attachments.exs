defmodule Keila.Repo.Migrations.EventsAddTemplateSignaturMessageAttachments do
  use Ecto.Migration

  def change do
    alter table("events_types") do
      add :template_id, references("templates", on_delete: :nilify_all)
      add :signatur, :string
    end

    alter table("events_events") do
      add :template_id, references("templates", on_delete: :nilify_all)
      add :signatur, :string
      add :access_code_in_emails, :boolean, null: false, default: true
    end

    # Files of a message (ADR 0003). The file content stays in the private
    # table `events_attachments`; it is never served under a public URL.
    # When a file is deleted before the message was sent, `file_id` becomes
    # NULL and the delivery fails instead of sending an incomplete message.
    create table("message_attachments") do
      add :message_id, references("messages", on_delete: :delete_all), null: false
      add :file_id, references("events_attachments", on_delete: :nilify_all)
      add :filename, :string, null: false
      add :content_type, :string, null: false
      add :position, :integer, null: false, default: 0

      timestamps(updated_at: false)
    end

    create index("message_attachments", [:message_id])
    create index("message_attachments", [:file_id])
  end
end
