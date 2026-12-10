defmodule Keila.Mailings.MessageAttachment do
  @moduledoc """
  A file attached to one message (ADR 0003).

  The row records which file, under which name and in which order, is sent
  with the message. The content itself is read from the private file store
  of the events module (`Keila.Events.Attachment`) when the message is
  delivered. If that file was deleted in the meantime, `file_id` is `nil`
  and the delivery fails.
  """
  use Keila.Schema, prefix: "nma"

  schema "message_attachments" do
    belongs_to(:message, Keila.Mailings.Message, type: Keila.Mailings.Message.Id)
    belongs_to(:file, Keila.Events.Attachment, type: Keila.Events.Attachment.Id)

    field(:filename, :string)
    field(:content_type, :string)
    field(:position, :integer, default: 0)

    timestamps(updated_at: false)
  end

  @spec creation_changeset(map()) :: Ecto.Changeset.t(t())
  def creation_changeset(params) do
    %__MODULE__{}
    |> cast(params, [:message_id, :file_id, :filename, :content_type, :position])
    |> validate_required([:message_id, :file_id, :filename, :content_type])
  end
end
