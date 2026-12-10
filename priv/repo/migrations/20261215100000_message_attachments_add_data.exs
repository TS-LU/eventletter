defmodule Keila.Repo.Migrations.MessageAttachmentsAddData do
  use Ecto.Migration

  # Files made for one message, such as the calendar file of the email that
  # announces the date of a poll (ADR 0011). They are stored with the message
  # instead of in `events_attachments`.

  def change do
    alter table("message_attachments") do
      add :data, :binary
    end
  end
end
